import AirsweeperKit
import Foundation
import Observation
import Security

/// One atomic record: a token never exists independently of its exact origin.
struct Profiles: Codable {
  struct Profile: Codable, Identifiable {
    let id: UUID
    let address: String
    let token: String?
    var bookmarkKey: String { "saved." + id.uuidString }
  }

  var saved: [Profile] = []
  var active: UUID?
  var current: Profile? { saved.first { $0.id == active } }

  mutating func select(_ server: Server, token: String?) {
    let address = server.url.absoluteString
    let id = saved.first { $0.address == address }?.id ?? UUID()
    saved.removeAll { $0.id == id }
    saved.insert(Profile(id: id, address: address, token: token), at: 0)
    active = id
  }

  /// Write the private mapping before removing legacy preferences. Safe to repeat after interruption.
  mutating func migrate(_ defaults: UserDefaults, persist: (Profiles) throws -> Void) throws {
    let legacy = defaults.string(forKey: "viewer")
    var moves: [String: String] = [:]
    for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("saved.") {
      guard let server = try? Server(String(key.dropFirst(6))) else { continue }
      let address = server.url.absoluteString
      if !saved.contains(where: { $0.address == address }) {
        saved.append(Profile(id: UUID(), address: address, token: nil))
      }
      moves[key] = saved.first { $0.address == address }?.bookmarkKey
    }
    guard legacy != nil || !moves.isEmpty else { return }
    if active == nil, let legacy, let server = try? Server(legacy) {
      select(server, token: nil)
    }
    try persist(self)
    for (key, destination) in moves {
      if let data = defaults.data(forKey: key) { defaults.set(data, forKey: destination) }
      defaults.removeObject(forKey: key)
    }
    defaults.removeObject(forKey: "viewer")
  }
}

private enum Vault {
  struct Failure: LocalizedError {
    var errorDescription: String? {
      "Set a device passcode, unlock this phone and try again. Saved servers require a passcode."
    }
  }

  static var key: [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "Airsweeper.connections",
      kSecAttrAccount as String: "profiles",
      kSecAttrSynchronizable as String: false,
    ]
  }

  static func load() throws -> Profiles {
    var query = key
    query[kSecReturnData as String] = true
    var value: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &value)
    if status == errSecItemNotFound { return Profiles() }
    guard status == errSecSuccess, let data = value as? Data,
      let profiles = try? JSONDecoder().decode(Profiles.self, from: data)
    else { throw Failure() }
    return profiles
  }

  static func store(_ profiles: Profiles) throws {
    let change: [String: Any] = [
      kSecValueData as String: try JSONEncoder().encode(profiles),
      // Unlike the migratable keychain classes, this also excludes same-device backups.
      kSecAttrAccessible as String: kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly,
    ]
    let status = SecItemUpdate(key as CFDictionary, change as CFDictionary)
    if status == errSecItemNotFound {
      let record = key.merging(change) { _, value in value }
      guard SecItemAdd(record as CFDictionary, nil) == errSecSuccess else { throw Failure() }
    } else if status != errSecSuccess {
      throw Failure()
    }
  }
}

@MainActor @Observable final class Connections {
  static let shared = Connections()
  private(set) var profiles = Profiles()
  private(set) var revision = UUID()
  private(set) var unavailable = false
  @ObservationIgnored private var connection: Viewer?

  private init() { reload() }

  func reload() {
    #if DEBUG
      if ViewerFixture.selected != nil {
        profiles.select(ViewerFixture.server, token: nil)
        return
      }
    #endif
    do {
      var stored = try Vault.load()
      try stored.migrate(.standard, persist: Vault.store)
      profiles = stored
      unavailable = false
    } catch { unavailable = true }
  }

  func apply(_ next: Profiles) throws {
    #if DEBUG
      if ViewerFixture.selected == nil { try Vault.store(next) }
    #else
      try Vault.store(next)
    #endif
    profiles = next
    connection?.close()
    connection = nil
    revision = UUID()
  }

  func viewer(for server: Server) -> Viewer {
    #if DEBUG
      if ListPlaybackFixture.selected { return ListPlaybackFixture.viewer }
      if ViewerFixture.selected != nil {
        return ProcessInfo.processInfo.arguments.contains("-fixture-decode")
          ? ViewerFixture.decodeViewer : ViewerFixture.viewer
      }
    #endif
    guard let current = profiles.current, current.address == server.url.absoluteString else {
      return Viewer(server: server)
    }
    if let connection, connection.server == server { return connection }
    let viewer = Viewer(server: server, token: current.token)
    connection = viewer
    return viewer
  }
}
