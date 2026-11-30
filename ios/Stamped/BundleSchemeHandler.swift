import Foundation
import WebKit
import UniformTypeIdentifiers

/// Serves the web app from the app bundle at stamped://localhost/…
/// A custom scheme (rather than file://) gives the page a stable origin,
/// so localStorage and IndexedDB work and persist between launches.
@MainActor
final class BundleSchemeHandler: NSObject, WKURLSchemeHandler {
    nonisolated static let scheme = "stamped"

    /// Every bundled resource, keyed by lowercased file name. Xcode may copy the
    /// Web folder flat or nested, so files are looked up by name, not by path.
    private let files: [String: URL] = {
        var map: [String: URL] = [:]
        guard let root = Bundle.main.resourceURL,
              let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey]) else { return map }
        for case let url as URL in walker {
            let isFile = (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) ?? false
            if isFile, map[url.lastPathComponent.lowercased()] == nil {
                map[url.lastPathComponent.lowercased()] = url
            }
        }
        return map
    }()

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let requestURL = task.request.url else {
            task.didFailWithError(URLError(.badURL))
            return
        }
        var name = requestURL.lastPathComponent
        if name.isEmpty || name == "/" { name = "index.html" }

        guard let fileURL = files[name.lowercased()], let data = try? Data(contentsOf: fileURL) else {
            let response = HTTPURLResponse(url: requestURL, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/plain"])!
            task.didReceive(response)
            task.didReceive(Data("Not found".utf8))
            task.didFinish()
            return
        }

        let response = HTTPURLResponse(url: requestURL, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [
            "Content-Type": Self.mimeType(for: fileURL),
            "Content-Length": String(data.count),
            "Cache-Control": "no-cache"
        ])!
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}

    private static func mimeType(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "html": return "text/html; charset=utf-8"
        case "js": return "text/javascript; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "json", "webmanifest": return "application/json"
        case "woff": return "font/woff"
        case "woff2": return "font/woff2"
        case "png": return "image/png"
        case "svg": return "image/svg+xml"
        default:
            return UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        }
    }
}
