import Foundation
import ShopCore
import StoreModel

/// A token belongs to one verified identity and exists only in memory.
@MainActor final class SessionIdentity: IdentityProvider {
  var session: SessionUser?
  func identify(alias: String, mode: SignInMode) async throws -> String {
    throw ServiceProblem.unauthorized
  }
  func signOut() async throws { session = nil }
  func token(for user: String) throws -> String {
    guard let session, session.id == user else { throw ServiceProblem.unauthorized }
    return session.accessToken
  }
}

@MainActor enum Runtime {
  static let shop = Brand.active
  static let identity = SessionIdentity()
  static let settings: ConnectionSettings? = {
    guard let file = Bundle.main.url(forResource: "Services", withExtension: "json"),
      let data = try? Data(contentsOf: file)
    else { return nil }
    return try? ConnectionSettings.read(data, for: shop.storeID)
  }()
  static let environment: StoreEnvironment = {
    let args = ProcessInfo.processInfo.arguments
    if args.contains("-uiTesting") { return .demo }
    if args.contains("-production") { return .production }
    if args.contains("-development") { return .development }
    return settings?.environment ?? .production
  }()
  static var demo: Bool { environment == .demo }
  static var accounts: Bool { environment != .production || settings?.login != nil }
  static var namespace: String { demo ? "" : environment.rawValue + "." + shop.storeID + "." }
  static let backend: (any StoreService)? = {
    if let adapter = shop.customService, !demo { return adapter }
    guard !demo else { return nil }
    if environment == .development {
      guard let url = URL(string: "http://127.0.0.1:8765/v1"),
        let config = try? ServiceConfig(
          environment: .development, baseURL: url, storeID: shop.storeID, currency: shop.currency)
      else { return nil }
      return RESTBackend(config: config, token: { $0 })
    }
    guard let settings,
      let config = try? settings.production(store: shop.storeID, currency: shop.currency)
    else { return nil }
    return RESTBackend(
      config: config, transport: shop.transport, format: shop.format,
      token: { user in try await Runtime.identity.token(for: user) })
  }()
  static var disk: CatalogDisk {
    CatalogDisk(
      url: (FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        ?? FileManager.default.temporaryDirectory).appendingPathComponent(
          namespace + "catalog.json"),
      storeID: shop.storeID, currency: shop.currency)
  }
  static var source: any CatalogSource {
    if let backend { return CachedCatalog(origin: backend, disk: disk) }
    return shop.bundled
  }
  static func initialCatalog() -> CatalogDocument? {
    if !demo, let cached = disk.read() { return cached }
    if environment == .production { return nil }
    return try? shop.load()
  }
  static var notice: CopyKey { environment == .development ? .devNote : .networkNote }
}
