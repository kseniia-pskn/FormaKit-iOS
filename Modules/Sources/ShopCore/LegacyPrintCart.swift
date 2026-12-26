import Foundation

enum LegacyPrintCart {
  private struct Legacy: Decodable {
    struct Line: Decodable {
      struct Poster: Decodable { let id: Int }
      let poster: Poster
      let format: String
      let count: Int
    }
    let lines: [Line]
  }
  static func decode(_ data: Data) throws -> [StoredLine] {
    let decoder = JSONDecoder()
    return try decoder.decode(Legacy.self, from: data).lines.compactMap {
      let variant: String
      switch $0.format {
      case "30 × 40": variant = "small"
      case "50 × 70": variant = "large"
      default: return nil
      }
      return StoredLine(
        key: CartKey(productID: String($0.poster.id), variantID: variant), count: $0.count)
    }
  }
}
