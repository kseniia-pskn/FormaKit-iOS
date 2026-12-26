import FormaDesign
import Foundation
import ShopCore
import StoreModel

/// Each storefront chooses its data source, identity, defaults and design overrides here.
struct ShopPreset {
  let catalogName: String
  let storeID: String
  let currency: Currency
  var format: any WireFormat = StandardWireFormat()
  var transport: any StoreTransport = SessionTransport()
  var customService: (any StoreService)? = nil
  var allowsThemePicker = true
  var theme: ThemePreset = .brand
  var language: Language = .english
  var design: [ThemePreset: ThemeTokens] = [:]
  var legacyCartKey: String? = nil
  var legacyStyleKey: String? = nil

  var bundled: BundledCatalogSource { BundledCatalogSource(name: catalogName) }
  var cartKey: String { legacyCartKey ?? "bag." + storeID + ".v2" }
  var styleKey: String { legacyStyleKey ?? "style." + storeID }
  var fallback: CatalogDocument {
    CatalogDocument(storeID: storeID, brand: storeID.uppercased(), currency: currency, products: [])
  }
  func load() throws -> CatalogDocument {
    let doc = try bundled.load()
    guard doc.storeID == storeID, doc.currency == currency else {
      throw CatalogError.incompatibleStore
    }
    return doc
  }
  func tokens(for preset: ThemePreset) -> ThemeTokens { design[preset] ?? ThemeTokens() }
}

// MARK: - Store selection
enum Brand {
  static let active = ShopPreset(catalogName: "lume", storeID: "lume", currency: .EUR,
    allowsThemePicker: false)
}
