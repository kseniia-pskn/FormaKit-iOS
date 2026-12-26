import Foundation
import ShopCore

public enum CatalogSort: String, CaseIterable, Sendable {
  case featured, cheapest, priciest, biggestDiscount, alphabetical
}

public struct Facet: Identifiable, Sendable {
  public var id: String { attribute.id }
  public let attribute: ProductAttribute
  public let options: [LocalizedCopy]
}

extension StoreConfiguration {
  public var facets: [Facet] {
    var ordered: [ProductAttribute] = []
    var values: [String: [LocalizedCopy]] = [:]
    var seen: [String: Set<String>] = [:]
    for product in products {
      for item in product.specifications + product.variants.flatMap(\.attributes) {
        if seen[item.id] == nil { ordered.append(item) }
        if seen[item.id, default: []].insert(item.value.localized()).inserted {
          values[item.id, default: []].append(item.value)
        }
      }
    }
    return ordered.compactMap { item in
      guard let options = values[item.id], options.count > 1 else { return nil }
      return Facet(attribute: item, options: options)
    }
  }
}

public struct CatalogFilter: Equatable, Sendable {
  public var collectionID: String?
  public var maxCents: Int?
  public var favoritesOnly = false
  public var inStockOnly = false
  public var saleOnly = false
  public var attributes: [String: Set<String>] = [:]
  public var sort: CatalogSort = .featured
  public init() {}
  public var activeCount: Int {
    attributes.count + (inStockOnly ? 1 : 0) + (saleOnly ? 1 : 0) + (maxCents == nil ? 0 : 1)
  }
  public mutating func toggle(_ id: String, value: String) {
    if attributes[id]?.contains(value) == true {
      attributes[id]?.remove(value)
      if attributes[id]?.isEmpty == true { attributes[id] = nil }
    } else {
      attributes[id, default: []].insert(value)
    }
  }

  /// All selected dimensions must match a single purchasable SKU when available.
  public func offer(for product: Product, query: String = "") -> ProductVariant? {
    let term = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let exact = term.isEmpty ? nil : product.variants.first { $0.sku.lowercased() == term }
    let matches = product.variants.filter { variant in
      if let exact, exact.id != variant.id { return false }
      if inStockOnly && !variant.isAvailable { return false }
      if saleOnly && variant.compareAt == nil { return false }
      let attributesForSKU = product.specifications + variant.attributes
      return attributes.allSatisfy { id, values in
        attributesForSKU.contains { $0.id == id && values.contains($0.value.localized()) }
      }
    }
    let available = matches.filter(\.isAvailable)
    let candidates = available.isEmpty ? matches : available
    let affordable = candidates.filter { variant in maxCents.map { variant.price <= $0 } ?? true }
    if sort == .biggestDiscount {
      return affordable.max { ($0.savingsPercent ?? 0) < ($1.savingsPercent ?? 0) }
    }
    return affordable.min { $0.price < $1.price }
  }

  func apply(to config: StoreConfiguration, query: String, favorites: Set<String>, language: String)
    -> [Product]
  {
    let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let group = config.collections.first { $0.id == collectionID }
    let exact = term.isEmpty ? nil : config.skuOwners[term.lowercased()]
    let matches: [(Product, ProductVariant)] = config.products.compactMap { product in
      if let exact, exact != product.id { return nil }
      let terms =
        Array(product.title.values) + Array(product.description.values)
        + product.variants.map(\.sku)
      guard group?.productIDs.contains(product.id) ?? true,
        !favoritesOnly || favorites.contains(product.id),
        term.isEmpty || terms.contains(where: { $0.localizedCaseInsensitiveContains(term) }),
        let offer = offer(for: product, query: term)
      else { return nil }
      return (product, offer)
    }
    if sort == .featured { return matches.map { $0.0 } }
    return matches.sorted { a, b in
      switch sort {
      case .featured: return false
      case .cheapest: return a.1.price < b.1.price
      case .priciest: return a.1.price > b.1.price
      case .biggestDiscount: return (a.1.savingsPercent ?? 0) > (b.1.savingsPercent ?? 0)
      case .alphabetical:
        return a.0.title.localized(language).compare(
          b.0.title.localized(language), options: [.caseInsensitive, .numeric],
          locale: Locale(identifier: language)) == .orderedAscending
      }
    }.map { $0.0 }
  }
}
