import Testing
import StoreModel
import ShopCore

@Test func generatedStore() throws {
  let catalog = try BundledCatalogSource(name: "lume").load()
  #expect(StoreConfiguration(catalog: catalog).products.count == catalog.products.count)
}
