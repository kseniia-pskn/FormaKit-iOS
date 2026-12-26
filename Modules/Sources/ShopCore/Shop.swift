import Foundation

public typealias LocalizedCopy = [String: String]
extension Dictionary where Key == String, Value == String {
  public func localized(_ language: String = "en") -> String {
    self[language] ?? self["en"] ?? ""
  }
}

public struct ProductAttribute: Codable, Hashable, Sendable, Identifiable {
  public let id: String
  public let name: LocalizedCopy
  public let value: LocalizedCopy
  public init(id: String, name: LocalizedCopy, value: LocalizedCopy) {
    self.id = id
    self.name = name
    self.value = value
  }
}

public struct ProductVariant: Codable, Hashable, Sendable, Identifiable {
  public let id: String
  public let sku: String
  public let title: LocalizedCopy
  public let price: Int
  public let compareAt: Int?
  public let stock: Int
  public let attributes: [ProductAttribute]
  public let image: String?

  public init(
    id: String, sku: String, title: LocalizedCopy, price: Int, compareAt: Int? = nil,
    stock: Int, attributes: [ProductAttribute] = [], image: String? = nil
  ) {
    self.id = id
    self.sku = sku
    self.title = title
    self.price = price
    self.compareAt = compareAt
    self.stock = stock
    self.attributes = attributes
    self.image = image
  }

  public var isAvailable: Bool { stock > 0 }
  public var savingsPercent: Int? {
    guard let old = compareAt, old > price, price >= 0 else { return nil }
    return Int(100 * Double(old - price) / Double(old))
  }
  public var orderLimit: Int { max(0, min(stock, 99)) }
  public func label(_ language: String) -> String {
    let name = title.localized(language)
    return name.isEmpty
      ? attributes.map { $0.value.localized(language) }.joined(separator: " · ") : name
  }
}

public struct Product: Codable, Hashable, Sendable, Identifiable {
  public let id: String
  public let title: LocalizedCopy
  public let description: LocalizedCopy
  public let images: [String]
  public let specifications: [ProductAttribute]
  public let variants: [ProductVariant]
  public init(
    id: String, title: LocalizedCopy, description: LocalizedCopy = [:],
    images: [String] = [], specifications: [ProductAttribute] = [], variants: [ProductVariant]
  ) {
    self.id = id
    self.title = title
    self.description = description
    self.images = images
    self.specifications = specifications
    self.variants = variants
  }
  public var available: Bool { variants.contains(where: \.isAvailable) }
  /// The lowest *purchasable* offer is the price advertised on the listing.
  public var startingVariant: ProductVariant? {
    let inStock = variants.filter(\.isAvailable)
    return (inStock.isEmpty ? variants : inStock).min { $0.price < $1.price }
  }
  public var cents: Int { startingVariant?.price ?? 0 }
  public var cover: String? { images.first ?? variants.compactMap(\.image).first }
  public func variant(_ id: String) -> ProductVariant? { variants.first { $0.id == id } }
  public func gallery(for variant: ProductVariant?) -> [String] {
    var seen = Set<String>()
    return (images + [variant?.image].compactMap { $0 }).filter { seen.insert($0).inserted }
  }
}

public struct CartKey: Codable, Hashable, Sendable {
  public let productID: String
  public let variantID: String
  public init(productID: String, variantID: String) {
    self.productID = productID
    self.variantID = variantID
  }
}
public struct StoredLine: Codable, Equatable, Sendable {
  public let key: CartKey
  public let count: Int
  public init(key: CartKey, count: Int) {
    self.key = key
    self.count = count
  }
}
public struct CartLine: Identifiable, Equatable, Sendable {
  public let product: Product
  public let variant: ProductVariant
  public fileprivate(set) var count: Int
  public var id: CartKey { CartKey(productID: product.id, variantID: variant.id) }
  public var subtotal: Int { count * variant.price }
  public var stored: StoredLine { StoredLine(key: id, count: count) }
  public var image: String? { variant.image ?? product.cover }
}

public struct Cart: Sendable, Equatable {
  public private(set) var lines: [CartLine] = []
  public init() {}
  public var count: Int { lines.reduce(0) { $0 + $1.count } }
  public var total: Int { lines.reduce(0) { $0 + $1.subtotal } }
  public var references: [StoredLine] { lines.map(\.stored) }
  public func quantity(_ key: CartKey) -> Int { lines.first { $0.id == key }?.count ?? 0 }
  @discardableResult public mutating func add(
    _ product: Product, variantID: String, quantity: Int = 1
  ) -> Bool {
    guard quantity > 0, let variant = product.variant(variantID), variant.isAvailable else {
      return false
    }
    let key = CartKey(productID: product.id, variantID: variantID)
    if let index = lines.firstIndex(where: { $0.id == key }) {
      // Keep the current offer and clamp to the current available quantity.
      let old = lines[index].count
      let next = min(variant.orderLimit, old + min(99, quantity))
      lines[index] = CartLine(product: product, variant: variant, count: next)
      return next > old
    }
    lines.append(
      CartLine(product: product, variant: variant, count: min(variant.orderLimit, quantity)))
    return true
  }
  @discardableResult public mutating func change(_ key: CartKey, by delta: Int) -> Bool {
    guard let i = lines.firstIndex(where: { $0.id == key }) else { return false }
    let previous = lines[i].count
    let next = previous + min(99, max(-99, delta))
    if next <= 0 {
      lines.remove(at: i)
      return true
    }
    lines[i].count = min(next, lines[i].variant.orderLimit)
    return lines[i].count != previous
  }
  public func receipt(currency: Currency, language: String = "en") -> String {
    lines.map {
      "\($0.product.title.localized(language)) · \($0.variant.label(language)) × \($0.count) — \(currency.format($0.subtotal))"
    }.joined(separator: "\n") + "\n\n" + currency.rawValue + " · " + currency.format(total)
  }
}

public enum Currency: String, Codable, Sendable, CaseIterable {
  case USD, EUR, GBP, UAH
  public func format(_ cents: Int) -> String {
    let symbol: String
    switch self {
    case .USD: symbol = "$"
    case .EUR: symbol = "€"
    case .GBP: symbol = "£"
    case .UAH: symbol = "₴"
    }
    return symbol
      + String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), Double(cents) / 100)
  }
}

public func emailDraft(recipient: String, body: String, subject: String = "FORMA order") -> URL? {
  guard !recipient.hasSuffix(".invalid"), recipient.contains("@"),
    recipient.allSatisfy({ $0.isLetter || $0.isNumber || "@._+-".contains($0) })
  else { return nil }
  let escaped = body.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
  let title = subject.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
  return URL(string: "mailto:\(recipient)?subject=\(title)&body=\(escaped)")
}
