import Foundation

/// Keeps an up-to-date copy of the whole book in the app's Documents folder,
/// which shows in Files › On My iPhone › Stamped and is included in iPhone backups.
/// It's a safety net if iOS ever clears the web view's storage.
final class AutoBackup {
    private let queue = DispatchQueue(label: "stamped.autobackup", qos: .utility)
    private let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    private var current: URL { docs.appendingPathComponent("Stamped Backup.stamped") }
    private var previous: URL { docs.appendingPathComponent("Stamped Backup (previous day).stamped") }
    private let infoKey = "autosave.info"

    func save(_ text: String, stamps: Int, completion: @escaping (Bool) -> Void) {
        let current = self.current, previous = self.previous
        queue.async {
            let fm = FileManager.default
            // Once a day, keep the old copy so an accidental erase can be undone.
            if let attrs = try? fm.attributesOfItem(atPath: current.path),
               let modified = attrs[.modificationDate] as? Date,
               Date().timeIntervalSince(modified) > 24 * 3600 {
                try? fm.removeItem(at: previous)
                try? fm.copyItem(at: current, to: previous)
            }
            let ok = (try? Data(text.utf8).write(to: current, options: .atomic)) != nil
            DispatchQueue.main.async {
                if ok { UserDefaults.standard.set(["date": Date().timeIntervalSince1970 * 1000, "stamps": stamps], forKey: self.infoKey) }
                completion(ok)
            }
        }
    }

    func info() -> [String: Any] {
        let exists = FileManager.default.fileExists(atPath: current.path)
        var out: [String: Any] = ["exists": exists]
        if exists, let saved = UserDefaults.standard.dictionary(forKey: infoKey) {
            out["date"] = saved["date"] ?? 0
            out["stamps"] = saved["stamps"] ?? 0
        } else if exists {
            // Restored from an iPhone backup without our note: count the stamps in the file.
            if let data = try? Data(contentsOf: current),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                out["stamps"] = (json["stamps"] as? [Any])?.count ?? 0
                let modified = (try? FileManager.default.attributesOfItem(atPath: current.path)[.modificationDate] as? Date) ?? Date()
                out["date"] = modified.timeIntervalSince1970 * 1000
            }
        }
        return out
    }

    func read(completion: @escaping (String?) -> Void) {
        let current = self.current
        queue.async {
            let text = (try? Data(contentsOf: current)).flatMap { String(data: $0, encoding: .utf8) }
            DispatchQueue.main.async { completion(text) }
        }
    }
}
