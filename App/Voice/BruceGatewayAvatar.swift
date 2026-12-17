import Foundation
import ImageIO

enum BruceGatewayAvatar {
  static func url(_ value: String?, origin: CloudflareAccessOrigin) -> URL? {
    guard let value, !value.isEmpty, value.utf8.count <= 4096,
      let url = URL(string: value, relativeTo: origin.url)?.absoluteURL,
      url.scheme?.lowercased() == "https", origin.contains(url)
    else { return nil }
    return url
  }

  static func image(
    for request: URLRequest, client: CloudflareAccessClient
  ) async throws -> CGImage? {
    let (data, response) = try await client.request(
      request, CloudflareAccessClient.maximumResponseBytes)
    try Task.checkCancellation()
    guard response.url == request.url, response.statusCode == 200,
      let mimeType = response.mimeType, mimeType.hasPrefix("image/")
    else { return nil }

    let cache = OpenClawAvatarCache.shared
    if mimeType == "image/svg+xml" {
      return await cache.image(for: EmbeddedRaster.read(from: data))
    }
    return await cache.image(data: data)
  }

  // Gateway's SVG wraps a single inline raster. Read that payload without rendering SVG content.
  private final class EmbeddedRaster: NSObject, XMLParserDelegate {
    private var elements: [String] = []
    private var image: String?

    static func read(from data: Data) -> String? {
      guard let xml = String(data: data, encoding: .utf8),
        !xml.utf8.contains(0), !xml.contains("<!DOCTYPE")
      else { return nil }
      let parser = XMLParser(data: data)
      let delegate = EmbeddedRaster()
      parser.shouldResolveExternalEntities = false
      parser.delegate = delegate
      return parser.parse() && parser.parserError == nil ? delegate.image : nil
    }

    func parser(
      _ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
      qualifiedName: String?, attributes: [String: String]
    ) {
      elements.append(name)
      switch elements {
      case ["svg"]: break
      case ["svg", "image"] where image == nil:
        guard let source = attributes["href"] ?? attributes["xlink:href"],
          ["webp", "png", "jpeg", "gif"].contains(where: {
            source.hasPrefix("data:image/\($0);base64,")
          })
        else {
          parser.abortParsing()
          return
        }
        image = source
      default: parser.abortParsing()
      }
    }

    func parser(
      _ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?
    ) {
      _ = elements.popLast()
    }
  }
}
