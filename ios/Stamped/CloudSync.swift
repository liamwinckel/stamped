import Foundation
import UIKit

/// Automatic iCloud sync. Each device writes its own copy of the book to the
/// app's iCloud Drive folder (iCloud Drive › Stamped), and reads the copies
/// your other devices wrote. The page merges them: newest change wins, and
/// deletions carry over.
final class CloudSync {
    static let containerID = "iCloud.com.liamwinckel.stamped"

    /// Called on the main thread with the text of a copy another device wrote.
    var onRemoteCopy: ((String, String) -> Void)?
    private(set) var available = false
    /// When this device last saved its copy to iCloud (ms since 1970).
    private(set) var lastWrite: Double = UserDefaults.standard.double(forKey: "cloud.lastWrite")
    /// When a copy from another device was last picked up (ms since 1970).
    private(set) var lastRemote: Double = UserDefaults.standard.double(forKey: "cloud.lastRemote")
    /// How many other devices have a copy in the folder.
    private(set) var devices = 0

    private let queue = DispatchQueue(label: "stamped.cloudsync", qos: .utility)
    private var folder: URL?
    private let deviceID: String
    private var seen: [String: Double]
    private var timer: Timer?

    init() {
        let defaults = UserDefaults.standard
        if let id = defaults.string(forKey: "cloud.deviceID") {
            deviceID = id
        } else {
            deviceID = String(UUID().uuidString.prefix(8)).lowercased()
            defaults.set(deviceID, forKey: "cloud.deviceID")
        }
        seen = (defaults.dictionary(forKey: "cloud.seen") as? [String: Double]) ?? [:]
        queue.async { [weak self] in
            let url = FileManager.default.url(forUbiquityContainerIdentifier: Self.containerID)?
                .appendingPathComponent("Documents", isDirectory: true)
            if let url { try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
            DispatchQueue.main.async {
                guard let self else { return }
                self.folder = url
                self.available = url != nil
                self.check()
            }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.check()
            self?.startTimer()
        }
        NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.timer?.invalidate()
            self?.timer = nil
        }
        startTimer()
    }

    private var fileName: String {
        "Stamped (\(UIDevice.current.model) \(deviceID)).stamped"
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in self?.check() }
    }

    /// Saves this device's copy. Called after every change (debounced by the page).
    func write(_ text: String) {
        guard let folder else { return }
        let url = folder.appendingPathComponent(fileName)
        queue.async {
            var error: NSError?
            NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &error) { target in
                try? Data(text.utf8).write(to: target, options: .atomic)
            }
            if error == nil {
                let now = Date().timeIntervalSince1970 * 1000
                DispatchQueue.main.async {
                    self.lastWrite = now
                    UserDefaults.standard.set(now, forKey: "cloud.lastWrite")
                }
            }
        }
    }

    /// Looks for newer copies from your other devices.
    func check() {
        guard let folder else { return }
        let mine = fileName
        let alreadySeen = seen
        queue.async { [weak self] in
            let fm = FileManager.default
            let keys: [URLResourceKey] = [.contentModificationDateKey, .ubiquitousItemDownloadingStatusKey]
            guard let items = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: []) else { return }
            var found: [(name: String, text: String, modified: Double)] = []
            var others = Set<String>()
            for url in items {
                let name = url.lastPathComponent
                let base = name.hasPrefix(".") && name.hasSuffix(".icloud") ? String(name.dropFirst().dropLast(7)) : name
                if base.hasSuffix(".stamped"), base != mine { others.insert(base) }
                // Not downloaded yet: ask iCloud for it and pick it up on the next check.
                if name.hasPrefix(".") && name.hasSuffix(".icloud") {
                    try? fm.startDownloadingUbiquitousItem(at: url)
                    continue
                }
                guard name.hasSuffix(".stamped"), name != mine else { continue }
                let values = try? url.resourceValues(forKeys: Set(keys))
                if let status = values?.ubiquitousItemDownloadingStatus, status != .current {
                    try? fm.startDownloadingUbiquitousItem(at: url)
                    continue
                }
                let modified = (values?.contentModificationDate ?? .distantPast).timeIntervalSince1970
                guard modified > (alreadySeen[name] ?? 0) else { continue }
                var text: String?
                var error: NSError?
                NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &error) { source in
                    text = (try? Data(contentsOf: source)).flatMap { String(data: $0, encoding: .utf8) }
                }
                if let text { found.append((name, text, modified)) }
            }
            let count = others.count
            DispatchQueue.main.async { self?.devices = count }
            guard !found.isEmpty else { return }
            DispatchQueue.main.async {
                guard let self else { return }
                self.lastRemote = Date().timeIntervalSince1970 * 1000
                UserDefaults.standard.set(self.lastRemote, forKey: "cloud.lastRemote")
                for copy in found.sorted(by: { $0.modified < $1.modified }) {
                    self.onRemoteCopy?(copy.text, copy.name)
                    self.seen[copy.name] = copy.modified
                }
                UserDefaults.standard.set(self.seen, forKey: "cloud.seen")
            }
        }
    }
}
