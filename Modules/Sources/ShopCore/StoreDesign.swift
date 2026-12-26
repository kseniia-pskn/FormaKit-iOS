import Foundation

/// Data-only design, suitable for the bundled catalog and GET /catalog.
public struct StoreDesign: Codable, Equatable, Sendable {
  public enum Face: String, Codable, Sendable { case serif, sans, rounded, mono }
  public enum Cards: String, Codable, Sendable { case clean, panel, editorial }
  public enum Mode: String, Codable, Sendable { case light, dark }
  public struct Palette: Codable, Equatable, Sendable {
    public let paper: String
    public let ink: String
    public let accent: String

    private func brightness(_ color: String) -> Double {
      let n = UInt32(color.dropFirst(), radix: 16) ?? 0
      func channel(_ shift: Int) -> Double {
        let v = Double((n >> shift) & 255) / 255
        return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
      }
      return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
    }
    public var actionInk: String { brightness(accent) > 0.17912878475 ? "#000000" : "#FFFFFF" }
    public var readable: Bool {
      let base = brightness(paper)
      return [ink, accent].allSatisfy { value in
        let other = brightness(value)
        return (max(base, other) + 0.05) / (min(base, other) + 0.05) >= 4.5
      }
    }
    fileprivate var valid: Bool {
      [paper, ink, accent].allSatisfy {
        $0.first == "#" && $0.utf8.count == 7
          && $0.dropFirst().allSatisfy { $0.isASCII && $0.isHexDigit }
      } && readable
    }
  }

  public let light: Palette
  public let dark: Palette
  public let mode: Mode
  public let face: Face
  public let cards: Cards
  public let radius: Int
  public let buttonRadius: Int
  public let splash: Bool
  public let wordmark: String
  public let logoPNG: String?

  public var colors: Palette { mode == .dark ? dark : light }
  public func validate() throws {
    guard light.valid, dark.valid, (0...32).contains(radius), (0...32).contains(buttonRadius),
      (1...32).contains(wordmark.utf16.count),
      !wordmark.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      wordmark.rangeOfCharacter(from: .controlCharacters) == nil
    else { throw CatalogError.invalid("Design") }
    if let logoPNG {
      guard logoPNG.utf8.count <= 400000, let data = Data(base64Encoded: logoPNG), data.count >= 45,
        data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82]),
        data.suffix(12).elementsEqual([0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130])
      else { throw CatalogError.invalid("Logo") }
      for offset in [16, 20] {
        let size = data[offset..<(offset + 4)].reduce(0) { $0 * 256 + Int($1) }
        guard (1...512).contains(size) else { throw CatalogError.invalid("Logo dimensions") }
      }
    }
  }
}
