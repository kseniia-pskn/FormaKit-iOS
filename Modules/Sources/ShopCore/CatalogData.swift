import Foundation

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

public struct StoreCollection: Codable, Hashable, Sendable, Identifiable {
  public let id: String
  public let titles: LocalizedCopy
  public let productIDs: Set<String>
  public let parentID: String?
  public init(id: String, titles: LocalizedCopy, productIDs: Set<String>, parentID: String? = nil) {
    self.id = id
    self.titles = titles
    self.productIDs = productIDs
    self.parentID = parentID
  }
  public func title(language: String) -> String { titles.localized(language) }
}

/// Versioned data contract used for both local JSON and a future API.
public struct CatalogDocument: Codable, Sendable {
  public let commerce: Commerce?
  public let design: StoreDesign?
  public let schemaVersion: Int
  public let storeID: String
  public let brand: String
  public let landingTitle: LocalizedCopy?
  public let heading: LocalizedCopy
  public let currency: Currency
  public let orders: String?
  public let collections: [StoreCollection]
  public let products: [Product]

  public init(
    storeID: String, brand: String, heading: LocalizedCopy = ["en": "Shop"],
    currency: Currency = .USD, orders: String? = nil, collections: [StoreCollection] = [],
    products: [Product], commerce: Commerce? = nil, landingTitle: LocalizedCopy? = nil,
    design: StoreDesign? = nil
  ) {
    self.landingTitle = landingTitle
    self.commerce = commerce
    self.design = design
    self.schemaVersion = 1
    self.storeID = storeID
    self.brand = brand
    self.heading = heading
    self.currency = currency
    self.orders = orders
    self.collections = collections
    self.products = products
  }

  public func validated() throws -> Self {
    guard schemaVersion == 1 else { throw CatalogError.schema(schemaVersion) }
    guard Self.idValid(storeID), !brand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      !heading.localized().isEmpty, landingTitle?.localized().isEmpty != true,
      products.count <= 10_000,
      Set(products.map(\.id)).count == products.count,
      Set(collections.map(\.id)).count == collections.count
    else { throw CatalogError.invalid("Catalog identity") }
    let ids = Set(products.map(\.id))
    try design?.validate()
    try commerce?.validate(productIDs: ids)
    var skus = Set<String>()
    let byID = Dictionary(uniqueKeysWithValues: collections.map { ($0.id, $0) })
    for group in collections {
      var seen: Set<String> = [group.id]
      var parent = group.parentID
      while let id = parent {
        guard let ancestor = byID[id], seen.insert(id).inserted, seen.count <= 12 else {
          throw CatalogError.invalid("Collection hierarchy")
        }
        parent = ancestor.parentID
      }
      guard Self.idValid(group.id), !group.title(language: "en").isEmpty,
        group.productIDs.isSubset(of: ids)
      else { throw CatalogError.invalid("Collection " + group.id) }
    }
    for product in products {
      guard Self.idValid(product.id), !product.title.localized().isEmpty, !product.variants.isEmpty,
        product.variants.count <= 100,
        Set(product.variants.map(\.id)).count == product.variants.count,
        Set(product.images).count == product.images.count,
        Self.attributesValid(product.specifications),
        product.images.allSatisfy(Self.imageValid)
      else { throw CatalogError.invalid("Product " + product.id) }
      for variant in product.variants {
        guard Self.idValid(variant.id), !variant.sku.isEmpty,
          !variant.sku.utf8.contains(where: { $0 < 32 || $0 == 127 }),
          variant.sku == variant.sku.trimmingCharacters(in: .whitespacesAndNewlines),
          skus.insert(variant.sku.lowercased()).inserted,
          (0...100_000_000).contains(variant.price), (0...1_000_000).contains(variant.stock),
          !variant.label("en").isEmpty, Self.attributesValid(variant.attributes),
          variant.compareAt.map({ $0 > variant.price && $0 <= 100_000_000 }) ?? true,
          variant.image.map(Self.imageValid) ?? true
        else { throw CatalogError.invalid("Variant " + product.id + "/" + variant.id) }
      }
    }
    return self
  }
  static func idValid(_ value: String) -> Bool {
    !value.isEmpty && value.count <= 100
      && value.utf8.allSatisfy { byte in
        (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte)
          || byte == 45 || byte == 95
      }
  }
  private static func imageValid(_ value: String) -> Bool {
    idValid(value)
      || (URLComponents(string: value).map {
        $0.scheme == "https" && $0.host != nil && $0.user == nil && $0.password == nil
      } ?? false)
  }
  private static func attributesValid(_ items: [ProductAttribute]) -> Bool {
    Set(items.map(\.id)).count == items.count
      && items.allSatisfy {
        idValid($0.id) && !$0.name.localized().isEmpty && !$0.value.localized().isEmpty
      }
  }
  public static func decode(_ data: Data) throws -> Self {
    try JSONDecoder().decode(Self.self, from: data).validated()
  }
}

public enum CatalogError: Error, Equatable, Sendable {
  case missingResource
  case schema(Int)
  case invalid(String)
  case invalidEndpoint
  case response(Int)
  case oversized, incompatibleStore
}
public protocol CatalogSource: Sendable {
  func fetch() async throws -> CatalogDocument
}
public struct JSONCatalogSource: CatalogSource {
  public let data: Data
  public init(data: Data) { self.data = data }
  public func fetch() async throws -> CatalogDocument { try CatalogDocument.decode(data) }
}
public struct BundledCatalogSource: CatalogSource {
  public let name: String
  public init(name: String) { self.name = name }
  public func load() throws -> CatalogDocument {
    guard let url = Bundle.module.url(forResource: name, withExtension: "json") else {
      throw CatalogError.missingResource
    }
    return try CatalogDocument.decode(Data(contentsOf: url))
  }
  public func fetch() async throws -> CatalogDocument { try load() }
}
public protocol CatalogHTTPClient: Sendable {
  func get(_ url: URL) async throws -> (Data, Int)
}
public struct URLSessionCatalogClient: CatalogHTTPClient {
  public init() {}
  public func get(_ url: URL) async throws -> (Data, Int) {
    var request = URLRequest(url: url, timeoutInterval: 20)
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    let (data, response) = try await URLSession.shared.data(for: request)
    guard let http = response as? HTTPURLResponse else { throw CatalogError.response(0) }
    return (data, http.statusCode)
  }
}
public struct RESTCatalogSource: CatalogSource {
  public let endpoint: URL
  private let client: any CatalogHTTPClient
  public init(endpoint: URL, client: any CatalogHTTPClient = URLSessionCatalogClient()) {
    self.endpoint = endpoint
    self.client = client
  }
  public func fetch() async throws -> CatalogDocument {
    guard endpoint.scheme == "https", endpoint.host != nil, endpoint.user == nil,
      endpoint.password == nil
    else { throw CatalogError.invalidEndpoint }
    let (data, status) = try await client.get(endpoint)
    guard (200..<300).contains(status) else { throw CatalogError.response(status) }
    guard data.count <= 8_000_000 else { throw CatalogError.oversized }
    return try CatalogDocument.decode(data)
  }
}

/// Version 2 persists identifiers and quantities only. The old 0.1–0.3
/// format embedded prices and print sizes; those stale prices are never reused.
public enum CartPersistence {
  private struct Envelope: Codable {
    let version: Int
    let lines: [StoredLine]
  }
  public static func encode(_ cart: Cart) throws -> Data {
    try JSONEncoder().encode(Envelope(version: 2, lines: cart.references))
  }
  public static func decode(_ data: Data, allowLegacy: Bool) throws -> [StoredLine] {
    let decoder = JSONDecoder()
    if let current = try? decoder.decode(Envelope.self, from: data) {
      guard current.version == 2 else { throw CatalogError.schema(current.version) }
      return current.lines
    }
    guard allowLegacy else { throw CatalogError.invalid("Cart format") }
    return try LegacyPrintCart.decode(data)
  }
  public static func restore(_ lines: [StoredLine], products: [Product]) -> (
    cart: Cart, adjusted: Bool
  ) {
    var cart = Cart()
    var adjusted = false
    let byID = Dictionary(products.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    for line in lines {
      guard (1...99).contains(line.count), let product = byID[line.key.productID] else {
        adjusted = true
        continue
      }
      let before = cart.quantity(line.key)
      cart.add(product, variantID: line.key.variantID, quantity: line.count)
      if cart.quantity(line.key) - before != line.count { adjusted = true }
    }
    return (cart, adjusted)
  }
}
