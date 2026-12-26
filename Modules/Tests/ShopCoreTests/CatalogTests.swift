import Testing
import ShopCore

@Test func generatedCatalog() throws {
  let catalog = try BundledCatalogSource(name: "lume").load()
  #expect(catalog.storeID == "lume")
  #expect(catalog.currency == .EUR)
  #expect(!catalog.products.isEmpty)
  #expect(catalog.design != nil)
}
