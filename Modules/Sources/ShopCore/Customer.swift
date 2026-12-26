import Foundation

public enum CustomerError: Error, Equatable, Sendable {
  case invalid, exists, missing, storage, unavailable
}

public struct Address: Codable, Equatable, Identifiable, Sendable {
  public let id: UUID
  public var label: String
  public var city: String
  public var street: String
  public init(id: UUID = UUID(), label: String = "", city: String = "", street: String = "") {
    self.id = id
    self.label = label
    self.city = city
    self.street = street
  }
  public var valid: Bool {
    [label, city, street].allSatisfy {
      !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.count <= 100
    }
  }
}

public struct NotificationSettings: Codable, Equatable, Sendable {
  public var orderUpdates = false
  public var offers = false
  public init() {}
}

public enum OrderStatus: String, Codable, Sendable, CaseIterable {
  case received, preparing, dispatched, delivered
  public func next(pickup: Bool) -> OrderStatus? {
    switch self {
    case .received: return .preparing
    case .preparing: return pickup ? .delivered : .dispatched
    case .dispatched: return .delivered
    case .delivered: return nil
    }
  }
}

/// Keep the values shown at confirmation, including prices, independent of future catalogs.
public struct PurchasedLine: Codable, Sendable, Identifiable, Equatable {
  public let id: CartKey
  public let sku: String
  public let thumbnail: String?
  public let title: LocalizedCopy
  public let variant: LocalizedCopy
  public let count: Int
  public let price: Int
  init(_ line: CartLine) {
    id = line.id
    sku = line.variant.sku
    thumbnail = line.image
    title = line.product.title
    variant = Dictionary(
      uniqueKeysWithValues: ["en", "uk", "ru"].map { ($0, line.variant.label($0)) })
    count = line.count
    price = line.variant.price
  }
}

public struct Purchase: Codable, Sendable, Identifiable, Equatable {
  public private(set) var id: UUID
  public func confirmed(as number: UUID) -> Purchase {
    var copy = self
    copy.id = number
    return copy
  }
  public let date: Date
  public let storeID: String
  public let currency: Currency
  public let lines: [PurchasedLine]
  public let discount: Int
  public let code: String?
  public let shipping: Int
  public let delivery: LocalizedCopy?
  public let pickup: Bool
  public private(set) var status: OrderStatus
  public var subtotal: Int { lines.reduce(0) { $0 + $1.price * $1.count } }
  public var total: Int { subtotal - discount + shipping }
  public var number: String { String(id.uuidString.prefix(8)) }
  public var statusSteps: [OrderStatus] {
    pickup ? [.received, .preparing, .delivered] : OrderStatus.allCases
  }
  public var nextStatus: OrderStatus? { status.next(pickup: pickup) }
  public mutating func advanceDemoStatus() {
    if let nextStatus { status = nextStatus }
  }
  public init(cart: Cart, catalog: CatalogDocument, quote: OrderQuote, orderID: UUID = UUID()) {
    id = orderID
    date = Date()
    storeID = catalog.storeID
    currency = catalog.currency
    lines = cart.lines.map(PurchasedLine.init)
    discount = quote.discount
    code = quote.discount > 0 ? quote.code : nil
    delivery = quote.delivery?.title
    shipping = quote.shipping
    pickup = quote.delivery?.requiresAddress == false
    status = .received
  }
}

public struct Customer: Codable, Identifiable, Equatable, Sendable {
  public let id: String
  public var name: String
  public var addresses: [Address] = []
  public var settings = NotificationSettings()
  public var orders: [Purchase] = []
  public init(id: String, name: String) {
    self.id = id
    self.name = name
  }
  public var primary: Address? { addresses.first }
}
