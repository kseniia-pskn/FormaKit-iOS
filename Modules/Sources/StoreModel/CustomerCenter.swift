import Foundation
import Observation
import ShopCore

public enum SignInMode: Sendable { case register, signIn }

/// A production adapter performs its own interactive sign-in and returns a stable provider subject.
/// SDK credentials and tokens must stay inside that adapter.
@MainActor public protocol IdentityProvider {
  func identify(alias: String, mode: SignInMode) async throws -> String
  func signOut() async throws
}

/// Local profile selector for fictional customers only. No credential verification.
@MainActor public struct DemoIdentityProvider: IdentityProvider {
  public init() {}
  public func identify(alias: String, mode: SignInMode) async throws -> String {
    let key = alias.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard (3...32).contains(key.utf8.count),
      key.utf8.allSatisfy({
        (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95
      })
    else { throw CustomerError.invalid }
    return "demo." + key
  }
  public func signOut() async throws {}
}

@MainActor public protocol CustomerRepository {
  func read(store: String, id: String) throws -> Customer?
  func write(store: String, customer: Customer) throws
  func remove(store: String, id: String) throws
}
extension CustomerRepository {
  public func remove(store: String, id: String) throws { throw CustomerError.unavailable }
}

@MainActor public final class MemoryCustomers: CustomerRepository {
  private var profiles: [String: [String: Customer]] = [:]
  public init() {}
  public func read(store: String, id: String) throws -> Customer? { profiles[store]?[id] }
  public func write(store: String, customer: Customer) throws {
    profiles[store, default: [:]][customer.id] = customer
  }
  public func remove(store: String, id: String) throws {
    profiles[store]?[id] = nil
  }
}

/// One atomically written local file per store. No active login is persisted.
@MainActor public final class FileCustomers: CustomerRepository {
  private let directory: URL
  public init(directory: URL) { self.directory = directory }
  private func file(_ store: String) throws -> URL {
    guard !store.isEmpty, store.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
    else { throw CustomerError.storage }
    return directory.appendingPathComponent(store + ".json")
  }
  private func load(_ store: String) throws -> [String: Customer] {
    let url = try file(store)
    guard FileManager.default.fileExists(atPath: url.path) else { return [:] }
    return try JSONDecoder().decode([String: Customer].self, from: Data(contentsOf: url))
  }
  public func read(store: String, id: String) throws -> Customer? { try load(store)[id] }
  public func write(store: String, customer: Customer) throws {
    var all = try load(store)
    all[customer.id] = customer
    try save(all, store: store)
  }
  public func remove(store: String, id: String) throws {
    var all = try load(store)
    all[id] = nil
    try save(all, store: store)
  }
  private func save(_ all: [String: Customer], store: String) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let data = try JSONEncoder().encode(all)
    #if os(iOS)
      try data.write(to: file(store), options: [.atomic, .completeFileProtection])
    #else
      try data.write(to: file(store), options: .atomic)
    #endif
  }
}

@MainActor @Observable public final class CustomerCenter {
  public private(set) var current: Customer?
  public private(set) var busy = false
  public private(set) var createdLocalProfile = false
  public func adoptVerifiedIdentity(id: String, name: String) throws {
    guard !id.isEmpty, current == nil, !busy else { throw CustomerError.unavailable }
    let existing = try repository.read(store: storeID, id: id)
    let profile = existing ?? Customer(id: id, name: String(name.prefix(100)))
    guard profile.id == id, !profile.name.isEmpty else { throw CustomerError.invalid }
    try repository.write(store: storeID, customer: profile)
    createdLocalProfile = existing == nil
    current = profile
  }
  func replaceCurrent(_ profile: Customer) throws {
    guard current?.id == profile.id else { throw CustomerError.unavailable }
    try edit { $0 = profile }
    createdLocalProfile = false
  }
  public let storeID: String
  private let provider: any IdentityProvider
  private let repository: any CustomerRepository
  public init(storeID: String, provider: any IdentityProvider, repository: any CustomerRepository) {
    self.storeID = storeID
    self.provider = provider
    self.repository = repository
  }

  public func enter(alias: String, name: String, mode: SignInMode) async throws {
    guard !busy, current == nil else { throw CustomerError.unavailable }
    busy = true
    defer { busy = false }
    let display = name.trimmingCharacters(in: .whitespacesAndNewlines)
    if mode == .register && !(1...100).contains(display.count) { throw CustomerError.invalid }
    let id = try await provider.identify(alias: alias, mode: mode)
    do {
      try Task.checkCancellation()
      guard !id.isEmpty else { throw CustomerError.invalid }
      let saved = try repository.read(store: storeID, id: id)
      if mode == .register {
        guard saved == nil else { throw CustomerError.exists }
        let profile = Customer(id: id, name: display)
        try repository.write(store: storeID, customer: profile)
        createdLocalProfile = true
        current = profile
      } else {
        guard let saved, saved.id == id else { throw CustomerError.missing }
        createdLocalProfile = false
        current = saved
      }
    } catch {
      try? await provider.signOut()
      throw error
    }
  }
  public func signOut() async throws {
    guard !busy else { throw CustomerError.unavailable }
    busy = true
    defer { busy = false }
    try await provider.signOut()
    current = nil
  }
  private func edit(_ block: (inout Customer) throws -> Void) throws {
    guard !busy, var profile = current else { throw CustomerError.unavailable }
    try block(&profile)
    try repository.write(store: storeID, customer: profile)
    current = profile
  }
  public func refreshHistory(using service: any StoreService) async throws {
    guard let id = current?.id else { throw CustomerError.missing }
    let before = current?.orders
    let orders = try await service.history(user: id)
    guard current?.id == id, current?.orders == before else { throw CustomerError.unavailable }
    try edit { $0.orders = orders }
  }
  public func deleteAccount(using service: (any StoreService)?) async throws {
    guard !busy, let id = current?.id else { throw CustomerError.missing }
    busy = true
    defer { busy = false }
    if let service { try await service.deleteAccount(user: id) }
    try repository.remove(store: storeID, id: id)
    try await provider.signOut()
    current = nil
    createdLocalProfile = false
  }
  public func rename(_ name: String) throws {
    let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard (1...100).contains(clean.count) else { throw CustomerError.invalid }
    try edit { $0.name = clean }
  }
  public func saveAddress(_ address: Address, primary: Bool = false) throws {
    guard address.valid else { throw CustomerError.invalid }
    try edit {
      if primary {
        $0.addresses.removeAll { $0.id == address.id }
        $0.addresses.insert(address, at: 0)
      } else if let index = $0.addresses.firstIndex(where: { $0.id == address.id }) {
        $0.addresses[index] = address
      } else {
        $0.addresses.append(address)
      }
    }
  }
  public func removeAddress(_ id: UUID) throws {
    try edit { $0.addresses.removeAll { $0.id == id } }
  }
  public func setPreferences(_ settings: NotificationSettings) throws {
    try edit { $0.settings = settings }
  }
  func record(_ order: Purchase) throws {
    guard order.storeID == storeID else { throw CustomerError.unavailable }
    try edit {
      if !$0.orders.contains(where: { $0.id == order.id }) { $0.orders.insert(order, at: 0) }
    }
  }
  public func advance(_ orderID: UUID) throws {
    try edit {
      guard let index = $0.orders.firstIndex(where: { $0.id == orderID }) else {
        throw CustomerError.missing
      }
      $0.orders[index].advanceDemoStatus()
    }
  }
}
