import UIKit
import Flutter
import AVFoundation
#if MOONLIGHT_PROTOTYPE
import CoreData
#if MOONLIGHT_PROTOTYPE
import CryptoKit
#endif
#endif

@main
@objc class AppDelegate: FlutterAppDelegate {
#if MOONLIGHT_PROTOTYPE
  private var moonlightChannel: FlutterMethodChannel?
#if MOONLIGHT_TAILNET
  private let moonlightTailnet = MoonlightTailnet()
  private var tailnetSceneGeneration = 0
#endif
  @objc private(set) var managedObjectContext: NSManagedObjectContext?

  @objc func saveContext() {
    guard let context = managedObjectContext else { return }
    context.perform {
      guard context.hasChanges else { return }
      do {
        try context.save()
      } catch {
        NSLog("Moonlight could not save its settings: %@", error.localizedDescription)
      }
    }
  }

  // Only earlier embedded Moonlight installations used these reserved filenames.
  // Never import an identity from the user-writable file-sharing directory.
  private static func retireSharedMoonlightIdentity() throws {
    let marker = "MoonlightSharedIdentityRetiredV1"
    guard !UserDefaults.standard.bool(forKey: marker) else { return }
    let files = FileManager.default
    let support = try files.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                appropriateFor: nil, create: false)
    let database = support.appendingPathComponent("RustDeskMoonlight.sqlite")
    var info = stat()
    if lstat(database.path, &info) == 0 {
      let documents = try files.url(for: .documentDirectory, in: .userDomainMask,
                                    appropriateFor: nil, create: false)
      guard MoonlightBridge.retireLegacyIdentity(at: documents) else {
        throw NSError(domain: "RustDesk.Moonlight", code: 3, userInfo: [
          NSLocalizedDescriptionKey: "Could not finish retiring the old Moonlight pairing files."
        ])
      }
    } else if errno != ENOENT {
      throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
    }
    UserDefaults.standard.set(true, forKey: marker)
  }

  private func prepareMoonlightStore() throws {
    guard managedObjectContext == nil else { return }
    guard let modelURL = Bundle.main.url(forResource: "Limelight", withExtension: "momd"),
          let model = NSManagedObjectModel(contentsOf: modelURL) else {
      throw NSError(domain: "RustDesk.Moonlight", code: 1, userInfo: [
        NSLocalizedDescriptionKey: "The embedded Moonlight data model is missing."
      ])
    }
    let folder = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask,
      appropriateFor: nil, create: true)
    let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
    try coordinator.addPersistentStore(
      ofType: NSSQLiteStoreType, configurationName: nil,
      at: folder.appendingPathComponent("RustDeskMoonlight.sqlite"), options: [
        NSMigratePersistentStoresAutomaticallyOption: true,
        NSInferMappingModelAutomaticallyOption: true,
      ])
    let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
    context.persistentStoreCoordinator = coordinator
    managedObjectContext = context
  }

  private func embeddedStreamProfile(_ value: Any?) -> [String: NSNumber]? {
    guard let profile = value as? [String: Any] else { return nil }
    var overrides: [String: NSNumber] = [:]
    for name in ["swapCommandControl", "swapButtons", "requirePrivacy"] {
      if let enabled = profile[name] as? Bool {
        overrides[name] = NSNumber(value: enabled)
      }
    }
    let sizes = ["1280x720": (1280, 720), "1920x1080": (1920, 1080),
                 "2560x1440": (2560, 1440), "2560x1600": (2560, 1600),
                 "3840x2160": (3840, 2160)]
    if let resolution = profile["resolution"] as? String,
       let (width, height) = sizes[resolution] {
      overrides["width"] = NSNumber(value: width)
      overrides["height"] = NSNumber(value: height)
    } else if let mode = profile["resolution"] as? String,
              mode == "matchDisplay" || mode == "matchSafeArea" {
      // Resolve the physical pixels in Moonlight at launch, after the window is visible.
      overrides["matchSafeArea"] = NSNumber(value: mode == "matchSafeArea")
    }
    if let fps = profile["fps"] as? Int, [30, 60, 120].contains(fps) {
      overrides["fps"] = NSNumber(value: fps)
    }
    if let bitrate = profile["bitrate"] as? Int,
       [5000, 10000, 20000, 40000, 80000].contains(bitrate) {
      overrides["bitrate"] = NSNumber(value: bitrate)
    }
    // The embedded bridge accepts NSNumber values. These match TemporarySettings.CODEC_PREF_*.
    if let codec = profile["codec"] as? String,
       let preference = ["auto", "H.264", "HEVC", "AV1"].firstIndex(of: codec) {
      overrides["codec"] = NSNumber(value: preference)
    }
    if let hdr = profile["hdr"] as? Bool {
      overrides["hdr"] = NSNumber(value: hdr)
    }
    return overrides.isEmpty ? nil : overrides
  }

  private func registerMoonlightChannel(with controller: FlutterViewController) {
    let channel = FlutterMethodChannel(name: "rustdesk/moonlight", binaryMessenger: controller.binaryMessenger)
    channel.setMethodCallHandler { [weak self, weak controller] call, result in
      let idiom = UIDevice.current.userInterfaceIdiom
      let supportedDevice = idiom == .phone || idiom == .pad
      if call.method == "available" {
        result(supportedDevice)
        return
      }
      if call.method == "tailnetAvailable" {
#if MOONLIGHT_TAILNET
        result(supportedDevice)
#else
        result(false)
#endif
        return
      }
#if MOONLIGHT_TAILNET
      if call.method == "tailnetWake" {
        guard let self, supportedDevice,
              let args = call.arguments as? [String: String],
              let peer = args["peer"], let name = args["name"], let target = args["target"] else {
          result(FlutterError(code: "invalid_wake_relay", message: "Enter a Tailnet wake relay and target.", details: nil))
          return
        }
        self.moonlightTailnet.wake(peer: peer, name: name, target: target) {
          switch $0 {
          case .success: result(nil)
          case .failure(let error):
            result(FlutterError(code: "wake_failed", message: error.localizedDescription, details: nil))
          }
        }
        return
      }
      if call.method == "tailnetStatus" {
        guard let self, supportedDevice else {
          result(["state": "Unavailable"])
          return
        }
        self.moonlightTailnet.status { result($0) }
        return
      }
      if call.method == "tailnetLogin" {
        guard let self, supportedDevice else {
          result(FlutterError(code: "unsupported_device", message: "Embedded Tailscale is available on iPhone and iPad.", details: nil))
          return
        }
        self.moonlightTailnet.login {
          switch $0 {
          case .success(let state): result(state)
          case .failure(let error):
            result(FlutterError(code: "tailnet_login", message: error.localizedDescription, details: nil))
          }
        }
        return
      }
#endif
      guard call.method == "open" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let arguments = call.arguments as? [String: Any], let host = arguments["host"] as? String,
            let address = MoonlightBridge.normalizedAddress(host) else {
        result(FlutterError(code: "invalid_host", message: "Enter the Sunshine private IP address or a local hostname, optionally with a port.", details: nil))
        return
      }
      guard supportedDevice else {
        result(FlutterError(code: "unsupported_device", message: "Embedded Moonlight is available on iPhone and iPad.", details: nil))
        return
      }
      guard let self, let controller else {
        result(FlutterError(code: "unavailable", message: "The MatchDesk window is not ready.", details: nil))
        return
      }
      do {
        try self.prepareMoonlightStore()
      } catch {
        result(FlutterError(code: "storage_unavailable", message: error.localizedDescription, details: nil))
        return
      }
      let streamProfile = self.embeddedStreamProfile(arguments["streamProfile"])
      let openFilesTitle = arguments["openFilesTitle"] as? String
      let labels = arguments["labels"]
      let resumeAppId = arguments["resumeAppId"] as? String
      let resumeCertificateDigest = arguments["resumeCertificateDigest"] as? String
      if arguments["resumeAppId"] != nil || arguments["resumeCertificateDigest"] != nil {
        guard resumeAppId?.range(of: "^[0-9]{1,10}$", options: .regularExpression) != nil,
              resumeCertificateDigest?.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil else {
          result(FlutterError(code: "invalid_resume", message: "The previous stream identity is unavailable.", details: nil))
          return
        }
      }
      let didPresent = {
        if openFilesTitle == nil { result(nil) }
      }
      let didExit: (Data?, String?) -> Void = { certificate, appId in
        guard openFilesTitle != nil else { return }
        guard let certificate else {
          result(nil)
          return
        }
        let fingerprint = SHA256.hash(data: certificate).map { String(format: "%02x", $0) }.joined()
        var handoff = ["certificateDigest": fingerprint]
        handoff["appId"] = appId
        result(handoff)
      }
      if arguments["useTailnet"] as? Bool == true {
#if MOONLIGHT_TAILNET
        self.openTailnetMoonlight(from: controller, peer: host, streamProfile: streamProfile,
                                  openFilesTitle: openFilesTitle, labels: labels, resumeAppId: resumeAppId,
                                  resumeCertificateDigest: resumeCertificateDigest, didPresent: didPresent,
                                  didExit: didExit, result: result)
#else
        result(FlutterError(code: "tailnet_unavailable", message: "This build does not include in-app Tailscale.", details: nil))
#endif
        return
      }
      if let error = MoonlightBridge.present(from: controller, address: address, loopbackOnly: false,
                                             streamProfile: streamProfile, openFilesTitle: openFilesTitle,
                                             labels: labels,
                                             resumeAppId: resumeAppId, resumeCertificateDigest: resumeCertificateDigest,
                                             onExit: didExit, completion: didPresent) {
        result(FlutterError(code: "presentation_unavailable", message: error.localizedDescription, details: nil))
      }
    }
    moonlightChannel = channel
  }

#if MOONLIGHT_TAILNET
  private func openTailnetMoonlight(from controller: FlutterViewController, peer: String,
                                   streamProfile: [String: NSNumber]?, openFilesTitle: String?,
                                   labels: Any?,
                                   resumeAppId: String?, resumeCertificateDigest: String?,
                                   didPresent: @escaping () -> Void, didExit: @escaping (Data?, String?) -> Void,
                                   result: @escaping FlutterResult) {
    let tailnet = moonlightTailnet
    let sceneGeneration = tailnetSceneGeneration
    tailnet.open(peer: peer) { [weak self, weak controller] outcome in
      guard self?.tailnetSceneGeneration == sceneGeneration else {
        result(FlutterError(code: "scene_disconnected", message: "Reopen MatchDesk before starting the stream.", details: nil))
        return
      }
      switch outcome {
      case .failure(let error):
        result(FlutterError(code: "tailnet_stream", message: error.localizedDescription, details: nil))
      case .success(let address):
        guard let controller, UIApplication.shared.applicationState == .active else {
          tailnet.closeForwarding()
          result(FlutterError(code: "window_unavailable", message: "Return to MatchDesk before opening game streaming.", details: nil))
          return
        }
        let onExit: (Data?, String?) -> Void = { [weak self] certificate, appId in
          let isCurrentScene = self?.tailnetSceneGeneration == sceneGeneration
          if isCurrentScene { tailnet.closeForwarding() }
          didExit(isCurrentScene ? certificate : nil, isCurrentScene ? appId : nil)
        }
        if let error = MoonlightBridge.present(from: controller, address: address, loopbackOnly: true,
                                               streamProfile: streamProfile, openFilesTitle: openFilesTitle,
                                               labels: labels,
                                               resumeAppId: resumeAppId, resumeCertificateDigest: resumeCertificateDigest,
                                               onExit: onExit, completion: didPresent) {
          tailnet.closeForwarding()
          result(FlutterError(code: "presentation_unavailable", message: error.localizedDescription, details: nil))
        }
      }
    }
  }

  func tailnetSceneDidDisconnect(window: UIWindow?) {
    guard let window, self.window === window else { return }
    retireTailnetScene()
  }

  private func retireTailnetScene() {
    tailnetSceneGeneration += 1
    moonlightTailnet.closeForwarding()
  }
#endif
#endif
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    do {
      // Mix remote audio with other apps while still respecting silent mode.
      try AVAudioSession.sharedInstance().setCategory(.ambient)
    } catch {
      NSLog("Failed to configure audio mixing: %@", error.localizedDescription)
    }
#if MOONLIGHT_PROTOTYPE
    DispatchQueue.global(qos: .utility).async {
      do {
        try AppDelegate.retireSharedMoonlightIdentity()
      } catch {
        NSLog("Moonlight identity cleanup will retry at next launch: %@", error.localizedDescription)
      }
    }
#endif
    dummyMethodToEnforceBundling();
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // With the UIScene life cycle, the FlutterViewController only exists once the scene
  // connects, and FlutterAppDelegate reaches its engine through `window`. A launch URL
  // also arrives with the scene instead of in launchOptions, so forward it to plugins here.
  func sceneWillConnect(window: UIWindow?, launchURL: URL?) {
#if MOONLIGHT_PROTOTYPE && MOONLIGHT_TAILNET
    if let previous = self.window, previous !== window {
      retireTailnetScene()
    }
#endif
    self.window = window
    GeneratedPluginRegistrant.register(with: self)
#if MOONLIGHT_PROTOTYPE
    if let controller = window?.rootViewController as? FlutterViewController {
      registerMoonlightChannel(with: controller)
    }
#endif
    var launchOptions: [UIApplication.LaunchOptionsKey: Any] = [:]
    if let launchURL = launchURL {
      launchOptions[.url] = launchURL
    }
    _ = super.application(UIApplication.shared, didFinishLaunchingWithOptions: launchOptions)
  }
    
  public func dummyMethodToEnforceBundling() {
      dummy_method_to_enforce_bundling();
    session_get_rgba(nil, 0);
  }
}
