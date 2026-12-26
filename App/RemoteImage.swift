import CryptoKit
import ImageIO
import ShopCore
import SwiftUI

/// Cache public image assets only. Limit disk use and decode to thumbnail size.
private actor PublicPictures {
  static let shared = PublicPictures()
  private let folder = URL.cachesDirectory.appendingPathComponent("FormaPublicImages")
  private let transport = SessionTransport()
  private func decoded(_ data: Data) -> CGImage? {
    guard data.count <= 12_000_000, let source = CGImageSourceCreateWithData(data as CFData, nil)
    else { return nil }
    let opts: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1600,
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary)
  }
  func image(_ url: URL) async throws -> CGImage {
    guard url.scheme == "https", url.user == nil, url.password == nil else {
      throw ServiceProblem.configuration
    }
    let key = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }
      .joined()
    let path = folder.appendingPathComponent(key)
    let old = (try? Data(contentsOf: path)).flatMap(decoded)
    if let old,
      let date = try? path.resourceValues(forKeys: [.contentModificationDateKey])
        .contentModificationDate,
      Date().timeIntervalSince(date) < 86_400
    {
      return old
    }
    do {
      let (data, status) = try await transport.send(URLRequest(url: url, timeoutInterval: 12))
      guard (200..<300).contains(status), let image = decoded(data) else {
        throw ServiceProblem.badResponse
      }
      try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try? data.write(to: path, options: .atomic)
      prune()
      return image
    } catch {
      if let old { return old }
      throw error
    }
  }
  private func prune() {
    let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
    guard
      let files = try? FileManager.default.contentsOfDirectory(
        at: folder, includingPropertiesForKeys: Array(keys))
    else { return }
    let sorted = files.compactMap { file -> (URL, Date, Int)? in
      guard let values = try? file.resourceValues(forKeys: keys) else { return nil }
      return (file, values.contentModificationDate ?? .distantPast, values.fileSize ?? 0)
    }.sorted { $0.1 > $1.1 }
    var size = 0
    for (file, _, bytes) in sorted {
      size += bytes
      if size > 64_000_000 { try? FileManager.default.removeItem(at: file) }
    }
  }
}

struct RemoteImage: View {
  let url: URL
  @State private var picture: CGImage?
  @State private var failed = false
  var body: some View {
    Group {
      if let picture {
        Image(decorative: picture, scale: 1).resizable().scaledToFit()
      } else if failed {
        Image(systemName: "photo")
      } else {
        Rectangle().fill(Color.secondary.opacity(0.10)).redacted(reason: .placeholder)
      }
    }.task(id: url) {
      picture = nil
      failed = false
      do {
        let result = try await PublicPictures.shared.image(url)
        try Task.checkCancellation()
        picture = result
      } catch { if !Task.isCancelled { failed = true } }
    }
  }
}
