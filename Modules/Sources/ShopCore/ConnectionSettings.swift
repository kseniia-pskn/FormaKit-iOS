import Foundation

/// Trusted, bundled settings. Never load service destinations from a remote product feed.
public struct ConnectionSettings: Decodable, Sendable {
  public let environment: StoreEnvironment
  public let baseURL: URL?
  public let catalog: String?
  public let account: String?
  public let orders: String?
  public let login: String?

  public static func read(_ data: Data, for store: String) throws -> Self {
    let settings = try JSONDecoder().decode([String: Self].self, from: data)
    guard let connection = settings[store] else { throw ServiceProblem.configuration }
    return connection
  }

  public func production(store: String, currency: Currency) throws -> ServiceConfig {
    guard let baseURL else { throw ServiceProblem.configuration }
    return try ServiceConfig(
      environment: .production, baseURL: baseURL, storeID: store, currency: currency,
      routes: ServiceRoutes(
        catalog: catalog ?? "catalog", account: account ?? "me",
        orders: orders ?? "orders", login: login))
  }
}
