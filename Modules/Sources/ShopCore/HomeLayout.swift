import Foundation

public enum ShopTab: String, CaseIterable, Codable, Sendable {
  case home, catalog, saved, bag
}

public struct HomeBlock: Codable, Sendable, Identifiable {
  public enum Kind: String, Codable, Sendable {
    case hero, shelf, categories, collections, sale, recent, benefits, reviews, faq
  }
  public struct Entry: Codable, Sendable {
    public let title: LocalizedCopy
    public let body: LocalizedCopy
  }

  public let id: String
  public let kind: Kind
  public let source: String?
  public let enabled: Bool?
  public let title: LocalizedCopy?
  public let productIDs: [String]?
  public let items: [Entry]?

  fileprivate init(_ id: String, _ kind: Kind, source: String? = nil) {
    self.id = id
    self.kind = kind
    self.source = source
    enabled = nil
    title = nil
    productIDs = nil
    items = nil
  }
}

extension CatalogDocument {
  public var shopTabs: [ShopTab] { commerce?.tabs ?? ShopTab.allCases }

  // Only an absent layout opts into the 0.7 defaults. An empty array is intentional.
  public var landingBlocks: [HomeBlock] {
    if let layout = commerce?.layout { return layout.filter { $0.enabled != false } }
    let legacy = (commerce?.home ?? []).enumerated().map { i, section in
      HomeBlock("legacy-\(i)", section.kind == .banner ? .hero : .shelf, source: section.id)
    }
    return legacy + [
      HomeBlock("groups", .collections), HomeBlock("sale", .sale),
      HomeBlock("recent", .recent),
    ]
  }

  public func source(for block: HomeBlock) -> HomeSection? {
    guard let source = block.source else { return nil }
    return commerce?.home.first { $0.id == source }
  }
}

extension Commerce {
  func validateLayout(productIDs: Set<String>) throws {
    if let tabs {
      guard tabs.contains(.home), tabs.contains(.catalog), Set(tabs).count == tabs.count
      else { throw CatalogError.invalid("Tabs") }
    }
    guard let layout else { return }
    var ids = Set<String>()
    var uniqueKinds = Set<HomeBlock.Kind>()
    for block in layout {
      let error = CatalogError.invalid("Home block " + block.id)
      let products = block.productIDs ?? []
      let source = home.first { $0.id == block.source }
      guard CatalogDocument.idValid(block.id), ids.insert(block.id).inserted,
        block.title?.localized().isEmpty != true,
        Set(products).isSubset(of: productIDs), Set(products).count == products.count,
        block.source == nil || source != nil
      else { throw error }
      switch block.kind {
      case .hero:
        guard source?.kind == .banner, block.items == nil, uniqueKinds.insert(.hero).inserted,
          !products.contains(source?.productIDs.first ?? "")
        else { throw error }
      case .shelf:
        guard block.items == nil,
          source == nil
            ? (!products.isEmpty && block.title != nil)
            : (source?.kind == .shelf && products.isEmpty)
        else { throw error }
      case .reviews, .benefits, .faq:
        guard source == nil, products.isEmpty, block.title != nil,
          let items = block.items, !items.isEmpty,
          items.allSatisfy({ !$0.title.localized().isEmpty && !$0.body.localized().isEmpty })
        else { throw error }
      case .recent, .sale, .collections, .categories:
        guard source == nil, products.isEmpty, block.items == nil,
          uniqueKinds.insert(block.kind).inserted
        else { throw error }
      }
    }
  }
}
