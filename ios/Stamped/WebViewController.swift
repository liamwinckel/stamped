import UIKit
import WebKit
import Photos
import CoreLocation

final class WebViewController: UIViewController {
    private static let startURL = URL(string: "\(BundleSchemeHandler.scheme)://localhost/index.html")!

    /// Blocks Google Fonts so the app never waits on the network; the bundled
    /// copies of the same fonts are injected by NativeBridge instead.
    private static let blockRemoteFonts = #"""
    [{"trigger":{"url-filter":"^https?://fonts\\.(googleapis|gstatic)\\.com"},"action":{"type":"block"}}]
    """#

    private var webView: WKWebView!
    private var statusStyle: UIStatusBarStyle = .lightContent
    private let location = LocationProvider()
    private let backups = AutoBackup()
    private lazy var haptics = Haptics(view: view)
    private let cloud = CloudSync()
    private let photoTrips = PhotoTrips()
    private let store = Store()
    private let widgets = WidgetStore()
    private var pageLoaded = false
    /// Text waiting to reach the page: opened files and iCloud copies from other devices.
    private var pending: [(function: String, text: String, name: String)] = []

    override var preferredStatusBarStyle: UIStatusBarStyle { statusStyle }

    override func loadView() {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(BundleSchemeHandler(), forURLScheme: BundleSchemeHandler.scheme)
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.dataDetectorTypes = []

        let content = config.userContentController
        content.addUserScript(WKUserScript(source: NativeBridge.script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        content.addScriptMessageHandler(WeakMessageHandler(self), contentWorld: .page, name: "stamped")

        let webView = WKWebView(frame: .zero, configuration: config)
        let navy = UIColor(named: "LaunchBackground") ?? .black
        webView.isOpaque = false
        webView.backgroundColor = navy
        webView.scrollView.backgroundColor = navy
        webView.underPageBackgroundColor = navy
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.allowsBackForwardNavigationGestures = false
        webView.allowsLinkPreview = false
        webView.navigationDelegate = self
        webView.uiDelegate = self
        #if DEBUG
        if #available(iOS 16.4, *) { webView.isInspectable = true }
        #endif
        self.webView = webView
        view = webView
        view.backgroundColor = navy
    }

    // Bigger screens (iPad, an opened iPhone Duo, Mac, Apple Vision Pro) get the same
    // passport, scaled up to fill the space comfortably instead of a small phone column.
    private var appliedZoom: CGFloat = 1
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard let webView else { return }
        let size = view.bounds.size
        let fit = min(size.width / 440, size.height / 800)
        let zoom = max(1, min(1.6, (fit * 20).rounded(.down) / 20))
        if abs(zoom - appliedZoom) > 0.01 {
            appliedZoom = zoom
            webView.pageZoom = zoom
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        cloud.onRemoteCopy = { [weak self] text, name in
            self?.pending.append(("__stampedSync", text, name))
            self?.deliver()
        }
        store.onChange = { [weak self] active in
            self?.pending.append(("__stampedPlus", active ? "1" : "0", "store"))
            self?.deliver()
        }
        NotificationCenter.default.addObserver(forName: PhotoTrips.openRequest, object: nil, queue: .main) { [weak self] _ in
            self?.openFindTripsIfAsked()
        }
        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "StampedBlockRemoteFonts",
            encodedContentRuleList: Self.blockRemoteFonts
        ) { [weak self] list, _ in
            guard let self else { return }
            if let list { self.webView.configuration.userContentController.add(list) }
            self.webView.load(URLRequest(url: Self.startURL))
        }
    }

    // MARK: Links from widgets, and files opened from Messages, AirDrop or the Files app

    /// stamped-app://stamp/<id>, stamped-app://plan, stamped-app://map … come from widgets.
    func handle(url: URL) {
        if url.scheme == WidgetStore.linkScheme {
            let path = "/" + [url.host ?? "", url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))].filter { !$0.isEmpty }.joined(separator: "/")
            pending.append(("__stampedRoute", path, "widget"))
            deliver()
        } else {
            open(url)
        }
    }

    func open(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) else { return }
        // Copies iOS drops into Documents/Inbox aren't needed once read.
        if url.path.contains("/Documents/Inbox/") { try? FileManager.default.removeItem(at: url) }
        pending.append(("__stampedReceive", text, url.lastPathComponent))
        deliver()
    }

    /// The Siri shortcut asked for the trip finder.
    private func openFindTripsIfAsked() {
        guard pageLoaded, PhotoTrips.takeOpenRequest() else { return }
        pending.append(("__stampedFindTrips", "", "siri"))
        deliver()
    }

    private func deliver(attempt: Int = 0) {
        guard pageLoaded, !pending.isEmpty else { return }
        let item = pending[0]
        webView.callAsyncJavaScript(
            "return window.\(item.function) ? window.\(item.function)(text, name) : false;",
            arguments: ["text": item.text, "name": item.name], in: nil, in: .page
        ) { [weak self] result in
            guard let self else { return }
            if case .success(let value) = result, (value as? Bool) == true {
                self.pending.removeFirst()
                self.deliver()
            } else if attempt < 30 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.deliver(attempt: attempt + 1) }
            }
        }
    }

    // MARK: Native features called from the page

    fileprivate func handle(_ body: [String: Any], reply: @escaping (Any?, String?) -> Void) {
        switch body["type"] as? String {
        case "haptic":
            if let style = body["style"] as? String {
                haptics.play(style, intensity: (body["intensity"] as? NSNumber)?.doubleValue ?? 1)
            } else {
                haptic(ms: (body["ms"] as? NSNumber)?.doubleValue ?? 15)
            }
            reply(true, nil)
        case "share":
            share(body, reply: reply)
        case "locate":
            let prompt = (body["prompt"] as? Bool) ?? true
            location.request(prompt: prompt) { result in
                switch result {
                case .success(let fix): reply(fix.dictionary, nil)
                case .failure(let error): reply(nil, error.message)
                }
            }
        case "autosave":
            let text = (body["text"] as? String) ?? ""
            let stamps = (body["stamps"] as? NSNumber)?.intValue ?? 0
            cloud.write(text)
            backups.save(text, stamps: stamps) { ok in reply(ok, ok ? nil : "Couldn't save") }
        case "cloudInfo":
            reply(["available": cloud.available, "lastWrite": cloud.lastWrite, "lastRemote": cloud.lastRemote, "devices": cloud.devices], nil)
        case "photoTrips":
            var home: CLLocationCoordinate2D?
            if let lat = (body["homeLat"] as? NSNumber)?.doubleValue, let lon = (body["homeLon"] as? NSNumber)?.doubleValue {
                home = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            }
            photoTrips.scan(home: home, deep: (body["deep"] as? Bool) ?? false) { result in reply(result, nil) }
        case "photoAccess":
            let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
            reply(status == .authorized ? "ok" : status == .limited ? "limited" : status == .notDetermined ? "notDetermined" : "denied", nil)
        case "photoImage":
            let id = (body["id"] as? String) ?? ""
            let max = CGFloat((body["max"] as? NSNumber)?.doubleValue ?? 1400)
            photoTrips.image(id: id, max: max) { url in
                if let url { reply(url, nil) } else { reply(nil, "Photo unavailable") }
            }
        case "widgetUpdate":
            let snapshot = (body["snapshot"] as? [String: Any]) ?? [:]
            let images = (body["images"] as? [String: String]) ?? [:]
            widgets.update(snapshot: snapshot, images: images) { ok in reply(ok, nil) }
        case "plusInfo":
            Task { reply(await store.info(), nil) }
        case "buyPlus":
            let id = (body["id"] as? String) ?? Store.yearly
            Task { reply(await store.buy(id, in: view.window?.windowScene), nil) }
        case "restorePlus":
            Task { reply(await store.restore(), nil) }
        case "managePlus":
            Task {
                await store.manage(in: view.window?.windowScene)
                await store.refresh()
                reply(store.isPlus, nil)
            }
        case "syncNow":
            cloud.check()
            reply(cloud.available, nil)
        case "autosaveInfo":
            reply(backups.info(), nil)
        case "readAutosave":
            backups.read { text in
                if let text { reply(text, nil) } else { reply(nil, "No saved copy") }
            }
        case "theme":
            if let hex = body["color"] as? String, let color = UIColor(cssColor: hex) { applyTheme(color) }
            reply(true, nil)
        default:
            reply(nil, "Unknown message")
        }
    }

    private func haptic(ms: Double) {
        haptics.play(ms < 10 ? "light" : (ms < 20 ? "medium" : "heavy"), intensity: 0.8)
    }

    private func applyTheme(_ color: UIColor) {
        view.backgroundColor = color
        webView.backgroundColor = color
        webView.scrollView.backgroundColor = color
        webView.underPageBackgroundColor = color
        view.window?.backgroundColor = color
        let newStyle: UIStatusBarStyle = color.isDark ? .lightContent : .darkContent
        if newStyle != statusStyle {
            statusStyle = newStyle
            UIView.animate(withDuration: 0.25) { self.setNeedsStatusBarAppearanceUpdate() }
        }
    }

    private func share(_ body: [String: Any], reply: @escaping (Any?, String?) -> Void) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("share-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        var items: [Any] = []
        for file in (body["files"] as? [[String: Any]]) ?? [] {
            guard let base64 = file["data"] as? String, let data = Data(base64Encoded: base64) else { continue }
            let type = (file["type"] as? String) ?? ""
            if type.hasPrefix("image/"), let image = UIImage(data: data) {
                items.append(image)
                continue
            }
            let url = folder.appendingPathComponent(Self.safeFileName((file["name"] as? String) ?? "file"))
            if (try? data.write(to: url)) != nil { items.append(url) }
        }
        if let text = body["text"] as? String, !text.isEmpty { items.append(text) }
        if let link = body["url"] as? String, !link.isEmpty, let url = URL(string: link) { items.append(url) }
        guard !items.isEmpty else { reply(nil, "Nothing to share"); return }

        let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = view
            popover.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
            popover.permittedArrowDirections = []
        }
        var answered = false
        sheet.completionWithItemsHandler = { _, completed, _, error in
            guard !answered else { return }
            answered = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 60) { try? FileManager.default.removeItem(at: folder) }
            if let error { reply(nil, error.localizedDescription) }
            else if completed { reply(true, nil) }
            else { reply(nil, "AbortError") }
        }
        topPresenter().present(sheet, animated: true)
    }

    private func topPresenter() -> UIViewController {
        var top: UIViewController = self
        while let next = top.presentedViewController { top = next }
        return top
    }

    private static func safeFileName(_ name: String) -> String {
        let cleaned = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        return cleaned.isEmpty ? "file" : cleaned
    }
}

// MARK: - Navigation and page dialogs

extension WebViewController: WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, let scheme = url.scheme?.lowercased() else {
            decisionHandler(.cancel); return
        }
        if scheme == "app-settings", let settings = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(settings)
            decisionHandler(.cancel); return
        }
        if ["http", "https", "mailto", "tel", "sms", "maps"].contains(scheme), action.targetFrame?.isMainFrame ?? true {
            UIApplication.shared.open(url)
            decisionHandler(.cancel); return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        pageLoaded = true
        deliver()
        cloud.check()
        openFindTripsIfAsked()
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url { UIApplication.shared.open(url) }
        return nil
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        pageLoaded = false
        webView.reload()
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        topPresenter().present(alert, animated: true)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
        topPresenter().present(alert, animated: true)
    }
}

// MARK: - Message handler that doesn't retain the controller

@MainActor
private final class WeakMessageHandler: NSObject, WKScriptMessageHandlerWithReply {
    weak var target: WebViewController?
    init(_ target: WebViewController) { self.target = target }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard let target, let body = message.body as? [String: Any] else { replyHandler(nil, "Unavailable"); return }
        target.handle(body, reply: replyHandler)
    }
}

// MARK: - Colour helpers

extension UIColor {
    /// Parses "#RGB", "#RRGGBB" or "rgb(r, g, b)".
    convenience init?(cssColor: String) {
        let s = cssColor.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if s.hasPrefix("#") {
            var hex = String(s.dropFirst())
            if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
            guard hex.count == 6, let v = UInt32(hex, radix: 16) else { return nil }
            self.init(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
            return
        }
        if s.hasPrefix("rgb") {
            let parts = s.components(separatedBy: CharacterSet(charactersIn: "0123456789.").inverted).compactMap(Double.init)
            guard parts.count >= 3 else { return nil }
            self.init(red: parts[0] / 255, green: parts[1] / 255, blue: parts[2] / 255, alpha: 1)
            return
        }
        return nil
    }

    var isDark: Bool {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return (0.299 * r + 0.587 * g + 0.114 * b) < 0.6
    }
}
