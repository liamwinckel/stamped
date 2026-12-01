import Foundation
import WidgetKit

/// Writes the snapshot the Home Screen widgets read: one JSON file plus the stamp,
/// photo and map pictures, in the folder the app shares with its widget extension.
final class WidgetStore {
    static let appGroup = "group.com.liamwinckel.stamped"
    static let linkScheme = "stamped-app"
    private let queue = DispatchQueue(label: "stamped.widgets", qos: .utility)

    private var folder: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Self.appGroup)?
            .appendingPathComponent("Widget", isDirectory: true)
    }

    func update(snapshot: [String: Any], images: [String: String], done: @escaping (Bool) -> Void) {
        queue.async {
            guard let folder = self.folder else { DispatchQueue.main.async { done(false) }; return }
            let fm = FileManager.default
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
            var keep = Set(["snapshot.json"])
            for (name, dataURL) in images {
                // Only plain file names: nothing from the page can write outside the folder.
                guard !name.contains("/"), !name.hasPrefix("."), let comma = dataURL.firstIndex(of: ","),
                      let data = Data(base64Encoded: String(dataURL[dataURL.index(after: comma)...])) else { continue }
                keep.insert(name)
                let url = folder.appendingPathComponent(name)
                if (try? Data(contentsOf: url)) != data { try? data.write(to: url, options: .atomic) }
            }
            // Pictures no longer used (a deleted stamp, an old theme) are removed.
            for name in (try? fm.contentsOfDirectory(atPath: folder.path)) ?? [] where !keep.contains(name) {
                try? fm.removeItem(at: folder.appendingPathComponent(name))
            }
            var ok = false
            if JSONSerialization.isValidJSONObject(snapshot), let data = try? JSONSerialization.data(withJSONObject: snapshot) {
                ok = (try? data.write(to: folder.appendingPathComponent("snapshot.json"), options: .atomic)) != nil
            }
            WidgetCenter.shared.reloadAllTimelines()
            DispatchQueue.main.async { done(ok) }
        }
    }
}
