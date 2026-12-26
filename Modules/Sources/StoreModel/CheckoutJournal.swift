import Foundation
import ShopCore

/// One unresolved checkout per storefront. Never assume a corrupt file means no order.
struct PendingCheckout: Codable {
  let key: UUID
  let owner: String?
  let request: OrderRequest
  let purchase: Purchase
}

@MainActor final class CheckoutJournal {
  let file: URL?
  private var memory: PendingCheckout?
  init(file: URL?) { self.file = file }

  func read() throws -> PendingCheckout? {
    guard let file else { return memory }
    do {
      return try JSONDecoder().decode(PendingCheckout.self, from: Data(contentsOf: file))
    } catch CocoaError.fileReadNoSuchFile { return nil }
  }

  func write(_ entry: PendingCheckout) throws {
    guard let file else { memory = entry; return }
    var dir = file.deletingLastPathComponent()
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let bytes = try JSONEncoder().encode(entry)
    #if os(iOS)
      var options = URLResourceValues()
      options.isExcludedFromBackup = true
      try dir.setResourceValues(options)
      try bytes.write(to: file, options: [.atomic, .completeFileProtection])
    #else
      try bytes.write(to: file, options: .atomic)
    #endif
  }

  func clear() throws {
    if let file { try FileManager.default.removeItem(at: file) }
    memory = nil
  }
}
