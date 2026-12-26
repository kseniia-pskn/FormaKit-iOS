import Foundation
import ShopCore

let paths = CommandLine.arguments.dropFirst()
if paths.isEmpty {
  print("Usage: swift run --package-path Modules ValidateCatalog <catalog.json> ...")
  exit(2)
}
var failed = false
for path in paths {
  do {
    let doc = try CatalogDocument.decode(Data(contentsOf: URL(fileURLWithPath: path)))
    let ids = doc.landingBlocks.map(\.id).joined(separator: ",")
    let tabs = doc.shopTabs.map(\.rawValue).joined(separator: ",")
    print("\(doc.storeID) | \(doc.products.count) products | \(ids) | \(tabs)")
  } catch {
    print("\(path) | \(error)")
    failed = true
  }
}
if failed { exit(1) }
