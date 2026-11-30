#if MOONLIGHT_PROTOTYPE && MOONLIGHT_TAILNET
import Darwin
import Foundation
import UIKit

final class MoonlightTailnet {
  private struct Reply: Decodable {
    var state: String?
    var authURL: String?
    var address: String?
    var error: String?

    var flutterStatus: [String: String] {
      var result = ["state": state ?? "Unknown"]
      if let error { result["error"] = error }
      return result
    }
  }

  private enum TailnetError: LocalizedError {
    case failure(String)

    var errorDescription: String? {
      switch self {
      case .failure(let message): return message
      }
    }
  }

  private let operations = DispatchQueue(label: "rustdesk.moonlight.tailnet", qos: .userInitiated)

  func status(completion: @escaping ([String: String]) -> Void) {
    operations.async {
      let status: [String: String]
      do {
        status = try self.readReply(RDTailnetStatus()).flutterStatus
      } catch {
        status = ["state": "Unavailable", "error": error.localizedDescription]
      }
      DispatchQueue.main.async { completion(status) }
    }
  }

  func login(completion: @escaping (Result<[String: String], Error>) -> Void) {
    operations.async {
      do {
        let reply = try self.waitForNode(self.startNode(), promptForLogin: true)
        let result = reply.flutterStatus
        if reply.state == "Running" || reply.state == "NeedsMachineAuth" {
          DispatchQueue.main.async { completion(.success(result)) }
          return
        }
        guard let value = reply.authURL, let url = URL(string: value),
              url.scheme == "https", url.host == "login.tailscale.com",
              url.port == nil, url.user == nil, url.password == nil,
              url.path.hasPrefix("/a/") else {
          throw TailnetError.failure("The Tailscale login link is not ready. Try Sign in again.")
        }
        DispatchQueue.main.async {
          UIApplication.shared.open(url, options: [:]) { opened in
            if opened {
              completion(.success(result))
            } else {
              completion(.failure(TailnetError.failure("Could not open the Tailscale sign-in page.")))
            }
          }
        }
      } catch {
        DispatchQueue.main.async { completion(.failure(error)) }
      }
    }
  }

  func open(peer: String, completion: @escaping (Result<String, Error>) -> Void) {
    operations.async {
      do {
        let status = try self.waitForNode(self.startNode(), promptForLogin: false)
        guard status.state == "Running" else {
          throw TailnetError.failure("Sign in to the in-app Tailscale connection and approve this iPad if required.")
        }
        let response = try peer.withCString { pointer in
          try self.readReply(RDOpenTailnetBridge(pointer))
        }
        if let error = response.error { throw TailnetError.failure(error) }
        guard let address = response.address, address == "127.0.0.1" else {
          RDCloseTailnetBridge()
          throw TailnetError.failure("The private Sunshine connection returned no local endpoint.")
        }
        DispatchQueue.main.async { completion(.success(address)) }
      } catch {
        DispatchQueue.main.async { completion(.failure(error)) }
      }
    }
  }

  func closeForwarding() {
    operations.async { RDCloseTailnetBridge() }
  }

  func wake(peer: String, name: String, target: String,
            completion: @escaping (Result<Void, Error>) -> Void) {
    operations.async {
      do {
        let status = try self.waitForNode(self.startNode(), promptForLogin: false)
        guard status.state == "Running" else {
          throw TailnetError.failure("Sign in to the in-app Tailscale connection before waking the computer.")
        }
        let reply = try peer.withCString { address in
          try name.withCString { domain in
            try target.withCString { id in
              try self.readReply(RDTailnetWake(address, domain, id))
            }
          }
        }
        if let error = reply.error { throw TailnetError.failure(error) }
        DispatchQueue.main.async { completion(.success(())) }
      } catch {
        DispatchQueue.main.async { completion(.failure(error)) }
      }
    }
  }

  private func startNode() throws -> Reply {
    let home = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask,
      appropriateFor: nil, create: true)
    var stateDirectory = home.appendingPathComponent("RustDeskTailnet", isDirectory: true)
    try FileManager.default.createDirectory(at: stateDirectory, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try stateDirectory.setResourceValues(values)
    return try stateDirectory.path.withCString { pointer in
      try readReply(RDStartTailnet(pointer))
    }
  }

  private func waitForNode(_ first: Reply, promptForLogin: Bool) throws -> Reply {
    var current = first
    for _ in 0..<12 {
      if let error = current.error { throw TailnetError.failure(error) }
      if current.state == "Running" || current.state == "NeedsMachineAuth" ||
          (promptForLogin ? current.authURL != nil : current.state == "NeedsLogin") {
        return current
      }
      Thread.sleep(forTimeInterval: 0.35)
      current = try readReply(RDTailnetStatus())
    }
    if let error = current.error { throw TailnetError.failure(error) }
    return current
  }

  private func readReply(_ pointer: UnsafeMutablePointer<CChar>?) throws -> Reply {
    guard let pointer else {
      throw TailnetError.failure("The embedded Tailscale service did not respond.")
    }
    defer { RDTailnetFree(pointer) }
    return try JSONDecoder().decode(Reply.self, from: Data(String(cString: pointer).utf8))
  }
}
#endif
