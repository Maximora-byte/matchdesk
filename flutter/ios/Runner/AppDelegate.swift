import UIKit
import Flutter
import AVFoundation
#if MOONLIGHT_PROTOTYPE
import CoreData
#endif

@main
@objc class AppDelegate: FlutterAppDelegate {
#if MOONLIGHT_PROTOTYPE
  private var moonlightChannel: FlutterMethodChannel?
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

  private func registerMoonlightChannel(with controller: FlutterViewController) {
    let channel = FlutterMethodChannel(name: "rustdesk/moonlight", binaryMessenger: controller.binaryMessenger)
    channel.setMethodCallHandler { [weak self, weak controller] call, result in
      if call.method == "available" {
        result(UIDevice.current.userInterfaceIdiom == .pad)
        return
      }
      guard call.method == "open" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let arguments = call.arguments as? [String: Any], let host = arguments["host"] as? String,
            let address = MoonlightBridge.normalizedAddress(host) else {
        result(FlutterError(code: "invalid_host", message: "Enter the Sunshine private IP address or a local hostname, optionally with a port.", details: nil))
        return
      }
      guard UIDevice.current.userInterfaceIdiom == .pad else {
        result(FlutterError(code: "unsupported_device", message: "Embedded Moonlight is available on iPad.", details: nil))
        return
      }
      guard let self, let controller else {
        result(FlutterError(code: "unavailable", message: "The RustDesk window is not ready.", details: nil))
        return
      }
      do {
        try self.prepareMoonlightStore()
      } catch {
        result(FlutterError(code: "storage_unavailable", message: error.localizedDescription, details: nil))
        return
      }
      if let error = MoonlightBridge.present(from: controller, address: address, completion: { result(nil) }) {
        result(FlutterError(code: "presentation_unavailable", message: error.localizedDescription, details: nil))
      }
    }
    moonlightChannel = channel
  }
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
