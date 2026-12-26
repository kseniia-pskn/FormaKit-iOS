import Foundation

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

public enum StoreEnvironment: String, Codable, Sendable { case demo, development, production }
public enum ServiceProblem: Error, Equatable, Sendable {
  case offline, configuration, unauthorized, conflict, badResponse
  case server(Int)
}

/// Relative routes only. A client may use a versioned API prefix in its base URL.
public struct ServiceRoutes: Sendable {
  public var catalog: String
  public var account: String
  public var orders: String
  public var login: String?
  public init(
    catalog: String = "catalog", account: String = "me", orders: String = "orders",
    login: String? = nil
  ) {
    self.catalog = catalog
    self.account = account
    self.orders = orders
    self.login = login
  }
}
public struct ServiceConfig: Sendable {
  public let environment: StoreEnvironment
  public let baseURL: URL
  public let routes: ServiceRoutes
  public let storeID: String
  public let currency: Currency
  public init(
    environment: StoreEnvironment, baseURL: URL, storeID: String, currency: Currency,
    routes: ServiceRoutes = ServiceRoutes()
  ) throws {
    guard environment != .demo, CatalogDocument.idValid(storeID),
      let host = baseURL.host, !host.isEmpty, baseURL.user == nil, baseURL.password == nil,
      baseURL.query == nil, baseURL.fragment == nil,
      baseURL.scheme == "https"
        || (environment == .development && baseURL.scheme == "http"
          && ["127.0.0.1", "localhost", "::1", "[::1]"].contains(host))
    else { throw ServiceProblem.configuration }
    for path in [routes.catalog, routes.account, routes.orders, routes.login].compactMap({ $0 }) {
      guard
        path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy({
          CatalogDocument.idValid(String($0))
        })
      else { throw ServiceProblem.configuration }
    }
    self.environment = environment
    self.baseURL = baseURL
    self.routes = routes
    self.storeID = storeID
    self.currency = currency
  }
}

public struct AccountSnapshot: Codable, Equatable, Sendable {
  public let storeID: String
  public let customer: Customer
  public let cart: [StoredLine]
  public let favorites: Set<String>
  public init(storeID: String, customer: Customer, cart: [StoredLine], favorites: Set<String>) {
    self.storeID = storeID
    self.customer = customer
    self.cart = cart
    self.favorites = favorites
  }
  public func validate(store: String, user: String) throws {
    guard storeID == store, customer.id == user, !user.isEmpty,
      !customer.name.isEmpty, customer.name.count <= 100, customer.addresses.allSatisfy(\.valid),
      Set(customer.addresses.map(\.id)).count == customer.addresses.count,
      Set(customer.orders.map(\.id)).count == customer.orders.count,
      cart.count <= 10_000, cart.allSatisfy({ (1...99).contains($0.count) }),
      Set(cart.map(\.key)).count == cart.count
    else { throw ServiceProblem.badResponse }
    for order in customer.orders {
      guard order.storeID == store, !order.lines.isEmpty, order.lines.count <= 10_000,
        Set(order.lines.map(\.id)).count == order.lines.count,
        order.lines.allSatisfy({
          (1...99).contains($0.count) && (0...100_000_000).contains($0.price)
        }),
        (0...order.subtotal).contains(order.discount), (0...100_000_000).contains(order.shipping)
      else { throw ServiceProblem.badResponse }
    }
  }
}
public struct VersionedAccount: Codable, Sendable {
  public let revision: Int
  public let state: AccountSnapshot
  public init(revision: Int, state: AccountSnapshot) {
    self.revision = revision
    self.state = state
  }
}
public struct OrderRequest: Codable, Sendable, Equatable {
  public let storeID: String
  public let currency: Currency
  public let lines: [StoredLine]
  public let promo: String?
  public let deliveryID: String?
  public let expectedTotal: Int
  public let name: String
  public let city: String
  public let street: String?
  public let email: String?
  public init(
    catalog: CatalogDocument, cart: Cart, quote: OrderQuote, name: String, city: String,
    street: String?, email: String? = nil
  ) {
    storeID = catalog.storeID
    currency = catalog.currency
    lines = cart.references
    promo = quote.discount > 0 ? quote.code : nil
    deliveryID = quote.delivery?.id
    expectedTotal = quote.total
    self.name = name
    self.city = city
    self.street = street
    self.email = email
  }
}
public struct OrderAcceptance: Codable, Sendable {
  public let id: UUID
  public let storeID: String
  public let currency: Currency
  public let total: Int
  public init(id: UUID, storeID: String, currency: Currency, total: Int) {
    self.id = id
    self.storeID = storeID
    self.currency = currency
    self.total = total
  }
}
public protocol AccountRemote: Sendable {
  func read(user: String) async throws -> VersionedAccount?
  func put(_ snapshot: AccountSnapshot, expected: Int) async throws -> Int
}
public protocol OrderRemote: Sendable {
  func submit(_ input: OrderRequest, user: String?, key: UUID) async throws -> OrderAcceptance
}
public protocol CheckoutRecovery: OrderRemote {
  func resolve(user: String?, key: UUID, closeIfMissing: Bool) async throws -> OrderAcceptance?
}
public protocol StoreBackend: CatalogSource, AccountRemote, OrderRemote {}
public protocol StoreService: StoreBackend, CheckoutRecovery {
  func login(email: String, password: String) async throws -> SessionUser
  func deleteAccount(user: String) async throws
  func history(user: String) async throws -> [Purchase]
}

public struct SessionUser: Decodable, Sendable {
  public let id: String
  public let name: String
  public let accessToken: String
  public init(id: String, name: String, accessToken: String) {
    self.id = id
    self.name = name
    self.accessToken = accessToken
  }
}
/// Override only the methods whose wire format differs from the default contract.
public protocol WireFormat: Sendable {
  func credentials(email: String, password: String) throws -> Data
  func session(_ data: Data) throws -> SessionUser
  func catalog(_ data: Data) throws -> CatalogDocument
  func account(_ data: Data) throws -> VersionedAccount
  func update(_ state: AccountSnapshot) throws -> Data
  func revision(_ data: Data) throws -> Int
  func order(_ request: OrderRequest) throws -> Data
  func acceptance(_ data: Data) throws -> OrderAcceptance
}
private struct Revision: Decodable { let revision: Int }
extension WireFormat {
  public func credentials(email: String, password: String) throws -> Data {
    try JSONEncoder().encode(["email": email, "password": password])
  }
  public func session(_ data: Data) throws -> SessionUser {
    try JSONDecoder().decode(SessionUser.self, from: data)
  }
  public func catalog(_ data: Data) throws -> CatalogDocument { try CatalogDocument.decode(data) }
  public func account(_ data: Data) throws -> VersionedAccount {
    try JSONDecoder().decode(VersionedAccount.self, from: data)
  }
  public func update(_ state: AccountSnapshot) throws -> Data { try JSONEncoder().encode(state) }
  public func revision(_ data: Data) throws -> Int {
    try JSONDecoder().decode(Revision.self, from: data).revision
  }
  public func order(_ request: OrderRequest) throws -> Data { try JSONEncoder().encode(request) }
  public func acceptance(_ data: Data) throws -> OrderAcceptance {
    try JSONDecoder().decode(OrderAcceptance.self, from: data)
  }
}
public struct StandardWireFormat: WireFormat { public init() {} }
public protocol StoreTransport: Sendable {
  func send(_ request: URLRequest) async throws -> (Data, Int)
}
private final class NoRedirects: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }
}
public struct SessionTransport: StoreTransport {
  private let session: URLSession
  public init() {
    let settings = URLSessionConfiguration.ephemeral
    settings.httpShouldSetCookies = false
    settings.urlCache = nil
    session = URLSession(configuration: settings, delegate: NoRedirects(), delegateQueue: nil)
  }
  public func send(_ request: URLRequest) async throws -> (Data, Int) {
    let (data, response) = try await session.data(for: request)
    guard let response = response as? HTTPURLResponse else { throw ServiceProblem.badResponse }
    return (data, response.statusCode)
  }
}

public struct RESTBackend: StoreService {
  public typealias TokenSource = @Sendable (String) async throws -> String
  private let config: ServiceConfig
  private let transport: any StoreTransport
  private let format: any WireFormat
  private let token: TokenSource
  public init(
    config: ServiceConfig, transport: any StoreTransport = SessionTransport(),
    format: any WireFormat = StandardWireFormat(),
    token: @escaping TokenSource = { _ in throw ServiceProblem.unauthorized }
  ) {
    self.config = config
    self.transport = transport
    self.format = format
    self.token = token
  }
  private func call(
    _ route: String, _ method: String = "GET", user: String? = nil,
    body: Data? = nil, key: UUID? = nil, expected: Int? = nil, requireResolution: Bool = false
  ) async throws -> Data {
    let url = config.baseURL.appendingPathComponent(route)
    var request = URLRequest(url: url, timeoutInterval: 16)
    request.httpMethod = method
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    request.setValue(config.storeID, forHTTPHeaderField: "X-Store-ID")
    if let user {
      let value = try await token(user)
      guard !value.isEmpty, !value.contains(where: { $0.isWhitespace }) else {
        throw ServiceProblem.unauthorized
      }
      request.setValue("Bearer " + value, forHTTPHeaderField: "Authorization")
    }
    if let body {
      request.httpBody = body
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    if let key { request.setValue(key.uuidString, forHTTPHeaderField: "Idempotency-Key") }
    if let expected {
      request.setValue("\"" + String(expected) + "\"", forHTTPHeaderField: "If-Match")
    }
    let response: (Data, Int)
    do { response = try await transport.send(request) } catch is URLError {
      throw ServiceProblem.offline
    }
    try Task.checkCancellation()
    let (bytes, status) = response
    switch status {
    case 200..<300: break
    case 401, 403: throw ServiceProblem.unauthorized
    case 409, 412: throw ServiceProblem.conflict
    default: throw ServiceProblem.server(status)
    }
    if requireResolution && !((status == 204 && bytes.isEmpty) || (status == 200 && !bytes.isEmpty)) {
      throw ServiceProblem.badResponse
    }
    guard bytes.count <= 8_000_000 else { throw CatalogError.oversized }
    return bytes
  }
  public func login(email: String, password: String) async throws -> SessionUser {
    guard let path = config.routes.login, config.baseURL.scheme == "https",
      !email.isEmpty, !password.isEmpty
    else { throw ServiceProblem.configuration }
    let data = try await call(
      path, "POST", body: format.credentials(email: email, password: password))
    let session = try format.session(data)
    guard !session.id.isEmpty, session.id.utf8.count <= 256, !session.name.isEmpty,
      !session.accessToken.isEmpty, !session.accessToken.contains(where: { $0.isWhitespace })
    else { throw ServiceProblem.badResponse }
    return session
  }
  public func fetch() async throws -> CatalogDocument {
    let doc = try format.catalog(await call(config.routes.catalog)).validated()
    guard doc.storeID == config.storeID, doc.currency == config.currency else {
      throw CatalogError.incompatibleStore
    }
    return doc
  }
  public func read(user: String) async throws -> VersionedAccount? {
    let bytes = try await call(config.routes.account, user: user)
    if bytes.isEmpty { return nil }
    let value = try format.account(bytes)
    try value.state.validate(store: config.storeID, user: user)
    guard value.revision > 0 else { throw ServiceProblem.badResponse }
    return value
  }
  public func put(_ snapshot: AccountSnapshot, expected: Int) async throws -> Int {
    try snapshot.validate(store: config.storeID, user: snapshot.customer.id)
    let result = try await call(
      config.routes.account, "PUT", user: snapshot.customer.id,
      body: format.update(snapshot), expected: expected)
    let revision = try format.revision(result)
    guard revision > expected else { throw ServiceProblem.badResponse }
    return revision
  }
  public func resolve(user: String?, key: UUID, closeIfMissing: Bool) async throws -> OrderAcceptance? {
    let data = try await call(config.routes.orders + "/pending", closeIfMissing ? "DELETE" : "GET",
      user: user, key: key, requireResolution: true)
    if data.isEmpty { return nil }
    return try format.acceptance(data)
  }
  public func deleteAccount(user: String) async throws {
    let result = try await call(config.routes.account, "DELETE", user: user, requireResolution: true)
    guard result.isEmpty else { throw ServiceProblem.badResponse }
  }
  public func history(user: String) async throws -> [Purchase] {
    let bytes = try await call(config.routes.orders, user: user)
    let orders = try JSONDecoder().decode([Purchase].self, from: bytes)
    var subject = Customer(id: user, name: "History")
    subject.orders = orders
    try AccountSnapshot(storeID: config.storeID, customer: subject, cart: [], favorites: [])
      .validate(store: config.storeID, user: user)
    guard orders.allSatisfy({ $0.currency == config.currency }) else { throw ServiceProblem.badResponse }
    return orders
  }
  public func submit(_ input: OrderRequest, user: String?, key: UUID) async throws
    -> OrderAcceptance
  {
    guard input.storeID == config.storeID, input.currency == config.currency, !input.lines.isEmpty
    else {
      throw ServiceProblem.badResponse
    }
    let data = try await call(
      config.routes.orders, "POST", user: user, body: format.order(input), key: key)
    let accepted = try format.acceptance(data)
    guard accepted.storeID == config.storeID, accepted.currency == config.currency,
      accepted.total == input.expectedTotal
    else { throw ServiceProblem.badResponse }
    return accepted
  }
}

/// Public catalog snapshots only. Private account data never enters this cache.
public struct CatalogDisk: Sendable {
  public let url: URL
  public let storeID: String
  public let currency: Currency
  public init(url: URL, storeID: String, currency: Currency) {
    self.url = url
    self.storeID = storeID
    self.currency = currency
  }
  public func read() -> CatalogDocument? {
    guard let bytes = try? Data(contentsOf: url), bytes.count <= 8_000_000,
      let doc = try? CatalogDocument.decode(bytes),
      doc.storeID == storeID, doc.currency == currency
    else { return nil }
    return doc
  }
  public func write(_ doc: CatalogDocument) throws {
    guard doc.storeID == storeID, doc.currency == currency else {
      throw CatalogError.incompatibleStore
    }
    let data = try JSONEncoder().encode(doc.validated())
    guard data.count <= 8_000_000 else { throw CatalogError.oversized }
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: url, options: .atomic)
  }
}
public struct CachedCatalog: CatalogSource {
  public let origin: any CatalogSource
  public let disk: CatalogDisk
  public init(origin: any CatalogSource, disk: CatalogDisk) {
    self.origin = origin
    self.disk = disk
  }
  public func fetch() async throws -> CatalogDocument {
    let fresh = try await origin.fetch().validated()
    guard fresh.storeID == disk.storeID, fresh.currency == disk.currency else {
      throw CatalogError.incompatibleStore
    }
    try Task.checkCancellation()
    try? disk.write(fresh)
    return fresh
  }
}
