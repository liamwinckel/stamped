import UIKit
import MapKit
import CoreLocation

// MARK: - Data from the page

struct MapStamp {
    let id: String, place: String, cc: String, date: String, label: String
    let coordinate: CLLocationCoordinate2D
    let image: UIImage?
}

struct MapWish {
    let id: String, place: String, cc: String
    let coordinate: CLLocationCoordinate2D
}

struct MapPayload {
    var stamps: [MapStamp] = []
    var wishes: [MapWish] = []
    var visited: Set<String> = []
    var accent: UIColor = UIColor(red: 0.89, green: 0.65, blue: 0.18, alpha: 1)
    var dark = false
    /// "navy" (a dark atlas in the app's ink colour) or "sepia" (old paper).
    var style = "navy"
    var tint = UIColor(red: 0.06, green: 0.16, blue: 0.36, alpha: 1)
    var countryNames: [String: String] = [:]

    init(_ d: [String: Any]) {
        func coord(_ x: [String: Any]) -> CLLocationCoordinate2D? {
            guard let lat = (x["lat"] as? NSNumber)?.doubleValue, let lon = (x["lon"] as? NSNumber)?.doubleValue else { return nil }
            let c = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            return CLLocationCoordinate2DIsValid(c) ? c : nil
        }
        for s in (d["stamps"] as? [[String: Any]]) ?? [] {
            guard let c = coord(s) else { continue }
            var image: UIImage?
            if let url = s["img"] as? String, let comma = url.firstIndex(of: ","),
               let data = Data(base64Encoded: String(url[url.index(after: comma)...])) {
                image = UIImage(data: data, scale: 3)
            }
            stamps.append(MapStamp(id: (s["id"] as? String) ?? UUID().uuidString, place: (s["place"] as? String) ?? "",
                                   cc: (s["cc"] as? String) ?? "", date: (s["date"] as? String) ?? "",
                                   label: (s["label"] as? String) ?? "", coordinate: c, image: image))
        }
        for w in (d["wishes"] as? [[String: Any]]) ?? [] {
            guard let c = coord(w) else { continue }
            wishes.append(MapWish(id: (w["id"] as? String) ?? UUID().uuidString, place: (w["place"] as? String) ?? "",
                                  cc: (w["cc"] as? String) ?? "", coordinate: c))
        }
        visited = Set((d["visited"] as? [String]) ?? [])
        if let hex = d["accent"] as? String, let c = UIColor(cssColor: hex) { accent = c }
        dark = (d["dark"] as? Bool) ?? false
        style = (d["style"] as? String) ?? "navy"
        if let hex = d["tint"] as? String, let c = UIColor(cssColor: hex) { tint = c }
        countryNames = (d["countryNames"] as? [String: String]) ?? [:]
    }
}

// MARK: - Annotations

final class StampAnnotation: NSObject, MKAnnotation {
    let stamp: MapStamp
    var coordinate: CLLocationCoordinate2D { stamp.coordinate }
    var title: String? { stamp.place }
    var subtitle: String? { stamp.label }
    init(_ s: MapStamp) { stamp = s }
}

final class WishAnnotation: NSObject, MKAnnotation {
    let wish: MapWish
    var coordinate: CLLocationCoordinate2D { wish.coordinate }
    var title: String? { wish.place }
    init(_ w: MapWish) { wish = w }
}

final class DropAnnotation: NSObject, MKAnnotation {
    let coordinate: CLLocationCoordinate2D
    var title: String? { nil }
    init(_ c: CLLocationCoordinate2D) { coordinate = c }
}

/// A wash of colour over the whole map (under the labels) so Apple's map takes on the app's look.
final class TintOverlay: MKPolygon {
    var color: UIColor = .clear
    var blend: CGBlendMode = .normal

    static func world(_ color: UIColor, _ blend: CGBlendMode) -> TintOverlay {
        let w = MKMapRect.world
        var pts = [MKMapPoint(x: w.minX, y: w.minY), MKMapPoint(x: w.maxX, y: w.minY),
                   MKMapPoint(x: w.maxX, y: w.maxY), MKMapPoint(x: w.minX, y: w.maxY)]
        let n = pts.count
        let o = TintOverlay(points: &pts, count: n)
        o.color = color
        o.blend = blend
        return o
    }
}

/// A stamp sitting on the map like it was pressed there: slightly turned, with a soft shadow.
final class StampAnnotationView: MKAnnotationView {
    static let reuse = "stamp"
    private let imageView = UIImageView()

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 58, height: 58)
        clusteringIdentifier = "stamp"
        collisionMode = .circle
        displayPriority = .defaultHigh
        imageView.frame = bounds
        imageView.contentMode = .scaleAspectFit
        addSubview(imageView)
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.28
        layer.shadowRadius = 5
        layer.shadowOffset = CGSize(width: 0, height: 3)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func prepareForDisplay() {
        super.prepareForDisplay()
        guard let a = annotation as? StampAnnotation else { return }
        imageView.image = a.stamp.image ?? UIImage(systemName: "seal.fill")
        let turn = CGFloat(abs(a.stamp.id.hashValue % 17) - 8) * .pi / 180
        imageView.transform = CGAffineTransform(rotationAngle: turn)
    }

    override func setSelected(_ selected: Bool, animated: Bool) {
        super.setSelected(selected, animated: animated)
        UIView.animate(withDuration: 0.45, delay: 0, usingSpringWithDamping: 0.55, initialSpringVelocity: 0.6) {
            self.transform = selected ? CGAffineTransform(scaleX: 1.35, y: 1.35) : .identity
        }
        zPriority = selected ? .max : .defaultUnselected
    }
}

/// Several stamps close together: a little stack with a count.
final class StampClusterView: MKAnnotationView {
    static let reuse = "stampCluster"
    private var stack: [UIImageView] = []
    private let badge = UILabel()

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 66, height: 66)
        collisionMode = .circle
        displayPriority = .required
        for i in 0..<3 {
            let v = UIImageView(frame: bounds.insetBy(dx: 5, dy: 5))
            v.contentMode = .scaleAspectFit
            v.transform = CGAffineTransform(rotationAngle: CGFloat(i - 1) * 0.22).translatedBy(x: CGFloat(i - 1) * 5, y: 0)
            addSubview(v)
            stack.append(v)
        }
        badge.font = .systemFont(ofSize: 12, weight: .bold)
        badge.textAlignment = .center
        badge.textColor = .white
        badge.backgroundColor = UIColor(white: 0.08, alpha: 0.85)
        badge.layer.cornerRadius = 11
        badge.layer.masksToBounds = true
        addSubview(badge)
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.3
        layer.shadowRadius = 6
        layer.shadowOffset = CGSize(width: 0, height: 3)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func prepareForDisplay() {
        super.prepareForDisplay()
        guard let cluster = annotation as? MKClusterAnnotation else { return }
        let members = cluster.memberAnnotations.compactMap { $0 as? StampAnnotation }
        for (i, v) in stack.enumerated() {
            let pick = members.count > i ? members[members.count - 1 - i] : nil
            v.image = pick?.stamp.image
            v.isHidden = pick == nil
        }
        badge.text = "\(cluster.memberAnnotations.count)"
        let w = max(22, badge.intrinsicContentSize.width + 12)
        badge.frame = CGRect(x: bounds.maxX - w + 4, y: -2, width: w, height: 22)
    }
}

// MARK: - Map screen

final class MapViewController: UIViewController {
    /// Asks the page to do something (stamp a place, add to the bucket list…). The reply comes back as JSON-ish values.
    var onAction: ((String, [String: Any], @escaping (Any?) -> Void) -> Void)?

    private var payload: MapPayload
    private let map = MKMapView()
    private let geocoder = CLGeocoder()
    private var pinGeocoder: CLGeocoder?
    private let haptic = UIImpactFeedbackGenerator(style: .medium)

    private var stampAnnotations: [StampAnnotation] = []
    private var wishAnnotations: [WishAnnotation] = []
    private var countryOverlays: [MKOverlay] = []
    private var tintOverlays: [MKOverlay] = []
    private var cardGeneration = 0
    private var routeOverlays: [MKOverlay] = []
    private var drop: DropAnnotation?

    private var showCountries = true, showStamps = true, showWishes = true, satellite = false

    // Chrome
    private let closeButton = UIButton(type: .system)
    private let layersButton = UIButton(type: .system)
    private let searchShell = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterial))
    private let searchField = UITextField()
    private let resultsShell = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterial))
    private let resultsTable = UITableView(frame: .zero, style: .plain)
    private let completer = MKLocalSearchCompleter()
    private var results: [MKLocalSearchCompletion] = []
    private let card = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
    private let cardStack = UIStackView()
    private var cardBottom: NSLayoutConstraint!
    private let caption = PaddedLabel()

    // Replay
    private var replaying = false
    private var replayIndex = 0
    private var didIntro = false

    init(payload: MapPayload) {
        self.payload = payload
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
        modalTransitionStyle = .crossDissolve
    }
    required init?(coder: NSCoder) { fatalError() }

    override var preferredStatusBarStyle: UIStatusBarStyle { satellite || payload.dark ? .lightContent : .darkContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = payload.dark ? .dark : .light
        map.overrideUserInterfaceStyle = payload.dark ? .dark : .light
        view.backgroundColor = .black
        view.tintColor = payload.accent
        buildMap()
        buildChrome()
        addAnnotations()
        loadCountries()
        showSummary(animated: false)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didIntro else { return }
        didIntro = true
        // Start on the globe, then glide in to your stamps.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.fitAll(duration: 2.2) }
    }

    // MARK: Map

    private func buildMap() {
        map.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(map)
        NSLayoutConstraint.activate([
            map.topAnchor.constraint(equalTo: view.topAnchor), map.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            map.leadingAnchor.constraint(equalTo: view.leadingAnchor), map.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        map.delegate = self
        map.preferredConfiguration = explore()
        map.selectableMapFeatures = [.pointsOfInterest, .territories, .physicalFeatures]
        map.showsCompass = false
        applyTint()
        map.register(StampAnnotationView.self, forAnnotationViewWithReuseIdentifier: StampAnnotationView.reuse)
        map.register(StampClusterView.self, forAnnotationViewWithReuseIdentifier: StampClusterView.reuse)
        let status = CLLocationManager().authorizationStatus
        map.showsUserLocation = status == .authorizedWhenInUse || status == .authorizedAlways

        let center = payload.stamps.last?.coordinate ?? CLLocationCoordinate2D(latitude: 30, longitude: -40)
        map.camera = MKMapCamera(lookingAtCenter: center, fromDistance: 28_000_000, pitch: 0, heading: 0)

        let press = UILongPressGestureRecognizer(target: self, action: #selector(longPress(_:)))
        press.minimumPressDuration = 0.4
        map.addGestureRecognizer(press)
        let tap = UITapGestureRecognizer(target: self, action: #selector(mapTapped))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        map.addGestureRecognizer(tap)
    }

    /// Only the kinds of places a traveller cares about, so the map stays calm.
    private static let travelPOIs = MKPointOfInterestFilter(including: [
        .museum, .nationalPark, .park, .beach, .amusementPark, .aquarium, .zoo, .theater,
        .winery, .stadium, .airport, .marina, .campground, .library, .university, .restaurant, .cafe, .hotel
    ])

    private func explore() -> MKMapConfiguration {
        let c = MKStandardMapConfiguration(elevationStyle: .realistic, emphasisStyle: .muted)
        c.pointOfInterestFilter = Self.travelPOIs
        return c
    }

    private func applyTint() {
        map.removeOverlays(tintOverlays)
        tintOverlays = []
        guard !satellite else { return }
        if payload.style == "sepia" {
            tintOverlays = [TintOverlay.world(UIColor(red: 0.45, green: 0.33, blue: 0.2, alpha: 0.55), .color),
                            TintOverlay.world(UIColor(red: 0.96, green: 0.91, blue: 0.82, alpha: 0.55), .multiply)]
        } else {
            tintOverlays = [TintOverlay.world(payload.tint.withAlphaComponent(0.62), .color),
                            TintOverlay.world(payload.tint.withAlphaComponent(0.18), .multiply)]
        }
        // Below the countries and routes, above roads, under the labels.
        for (i, o) in tintOverlays.enumerated() { map.insertOverlay(o, at: i, level: .aboveRoads) }
    }

    private func addAnnotations() {
        stampAnnotations = payload.stamps.map(StampAnnotation.init)
        wishAnnotations = payload.wishes.map(WishAnnotation.init)
        if showStamps { map.addAnnotations(stampAnnotations) }
        if showWishes { map.addAnnotations(wishAnnotations) }
    }

    private func loadCountries() {
        let visited = payload.visited
        guard !visited.isEmpty, let url = Bundle.main.url(forResource: "countries", withExtension: "geojson") else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            guard let data = try? Data(contentsOf: url),
                  let objects = try? MKGeoJSONDecoder().decode(data) else { return }
            var overlays: [MKOverlay] = []
            for case let feature as MKGeoJSONFeature in objects {
                guard let id = feature.identifier, visited.contains(id) else { continue }
                for g in feature.geometry {
                    if let o = g as? MKOverlay { overlays.append(o) }
                }
            }
            DispatchQueue.main.async {
                self.countryOverlays = overlays
                if self.showCountries { self.map.addOverlays(overlays, level: .aboveRoads) }
            }
        }
    }

    private func fitAll(duration: TimeInterval) {
        var coords = payload.stamps.map(\.coordinate)
        if coords.isEmpty { coords = payload.wishes.map(\.coordinate) }
        guard !coords.isEmpty else {
            if let user = map.userLocation.location?.coordinate {
                UIView.animate(withDuration: duration) { self.map.camera = MKMapCamera(lookingAtCenter: user, fromDistance: 8_000_000, pitch: 0, heading: 0) }
            }
            return
        }
        var rect = MKMapRect.null
        for c in coords {
            let p = MKMapPoint(c)
            rect = rect.union(MKMapRect(x: p.x - 40_000, y: p.y - 40_000, width: 80_000, height: 80_000))
        }
        let padding = UIEdgeInsets(top: 130, left: 50, bottom: cardHeight() + 60, right: 50)
        UIView.animate(withDuration: duration, delay: 0, options: [.curveEaseInOut, .allowUserInteraction]) {
            self.map.setVisibleMapRect(rect, edgePadding: padding, animated: false)
        }
    }

    private func cardHeight() -> CGFloat { max(150, card.bounds.height) }

    // MARK: Chrome

    private func glassButton(_ b: UIButton, symbol: String) {
        let glass = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterial))
        glass.isUserInteractionEnabled = false
        glass.layer.cornerRadius = 22
        glass.clipsToBounds = true
        glass.translatesAutoresizingMaskIntoConstraints = false
        b.insertSubview(glass, at: 0)
        NSLayoutConstraint.activate([glass.topAnchor.constraint(equalTo: b.topAnchor), glass.bottomAnchor.constraint(equalTo: b.bottomAnchor),
                                     glass.leadingAnchor.constraint(equalTo: b.leadingAnchor), glass.trailingAnchor.constraint(equalTo: b.trailingAnchor)])
        b.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)), for: .normal)
        b.tintColor = .label
        b.translatesAutoresizingMaskIntoConstraints = false
        b.layer.shadowColor = UIColor.black.cgColor
        b.layer.shadowOpacity = 0.18
        b.layer.shadowRadius = 10
        b.layer.shadowOffset = CGSize(width: 0, height: 4)
        if let iv = b.imageView { b.bringSubviewToFront(iv) }
        NSLayoutConstraint.activate([b.widthAnchor.constraint(equalToConstant: 44), b.heightAnchor.constraint(equalToConstant: 44)])
    }

    private func buildChrome() {
        let safe = view.safeAreaLayoutGuide
        glassButton(closeButton, symbol: "xmark")
        closeButton.addTarget(self, action: #selector(close), for: .touchUpInside)
        closeButton.accessibilityLabel = "Close map"
        view.addSubview(closeButton)

        glassButton(layersButton, symbol: "square.3.layers.3d")
        layersButton.accessibilityLabel = "Map options"
        layersButton.showsMenuAsPrimaryAction = true
        layersButton.menu = layersMenu()
        view.addSubview(layersButton)

        // Search
        searchShell.layer.cornerRadius = 22
        searchShell.clipsToBounds = true
        searchShell.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(searchShell)
        let glass = UIImageView(image: UIImage(systemName: "magnifyingglass", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)))
        glass.tintColor = .secondaryLabel
        glass.contentMode = .scaleAspectFit
        glass.setContentHuggingPriority(.required, for: .horizontal)
        glass.setContentCompressionResistancePriority(.required, for: .horizontal)
        glass.translatesAutoresizingMaskIntoConstraints = false
        searchField.placeholder = "Search places"
        searchField.font = .systemFont(ofSize: 16, weight: .medium)
        searchField.returnKeyType = .search
        searchField.clearButtonMode = .whileEditing
        searchField.autocorrectionType = .no
        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.delegate = self
        searchField.addTarget(self, action: #selector(searchChanged), for: .editingChanged)
        searchShell.contentView.addSubview(glass)
        searchShell.contentView.addSubview(searchField)

        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]

        resultsShell.layer.cornerRadius = 20
        resultsShell.clipsToBounds = true
        resultsShell.translatesAutoresizingMaskIntoConstraints = false
        resultsShell.isHidden = true
        view.addSubview(resultsShell)
        resultsTable.backgroundColor = .clear
        resultsTable.dataSource = self
        resultsTable.delegate = self
        resultsTable.rowHeight = 56
        resultsTable.keyboardDismissMode = .onDrag
        resultsTable.translatesAutoresizingMaskIntoConstraints = false
        resultsShell.contentView.addSubview(resultsTable)

        // Bottom card
        card.layer.cornerRadius = 28
        card.layer.cornerCurve = .continuous
        card.clipsToBounds = true
        card.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(card)
        cardStack.axis = .vertical
        cardStack.spacing = 12
        cardStack.translatesAutoresizingMaskIntoConstraints = false
        card.contentView.addSubview(cardStack)

        caption.font = .systemFont(ofSize: 15, weight: .semibold)
        caption.textColor = .label
        caption.backgroundColor = UIColor.systemBackground.withAlphaComponent(0.85)
        caption.layer.cornerRadius = 18
        caption.layer.masksToBounds = true
        caption.alpha = 0
        caption.textAlignment = .center
        caption.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(caption)

        cardBottom = card.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -10)
        NSLayoutConstraint.activate([
            closeButton.topAnchor.constraint(equalTo: safe.topAnchor, constant: 8),
            closeButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            layersButton.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
            layersButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            searchShell.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
            searchShell.leadingAnchor.constraint(equalTo: closeButton.trailingAnchor, constant: 10),
            searchShell.trailingAnchor.constraint(equalTo: layersButton.leadingAnchor, constant: -10),
            searchShell.heightAnchor.constraint(equalToConstant: 44),
            glass.leadingAnchor.constraint(equalTo: searchShell.contentView.leadingAnchor, constant: 14),
            glass.widthAnchor.constraint(equalToConstant: 18),
            glass.heightAnchor.constraint(equalToConstant: 18),
            glass.centerYAnchor.constraint(equalTo: searchShell.contentView.centerYAnchor),
            searchField.leadingAnchor.constraint(equalTo: glass.trailingAnchor, constant: 8),
            searchField.trailingAnchor.constraint(equalTo: searchShell.contentView.trailingAnchor, constant: -8),
            searchField.topAnchor.constraint(equalTo: searchShell.contentView.topAnchor),
            searchField.bottomAnchor.constraint(equalTo: searchShell.contentView.bottomAnchor),
            resultsShell.topAnchor.constraint(equalTo: searchShell.bottomAnchor, constant: 8),
            resultsShell.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            resultsShell.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            resultsShell.heightAnchor.constraint(equalToConstant: 280),
            resultsTable.topAnchor.constraint(equalTo: resultsShell.contentView.topAnchor, constant: 4),
            resultsTable.bottomAnchor.constraint(equalTo: resultsShell.contentView.bottomAnchor, constant: -4),
            resultsTable.leadingAnchor.constraint(equalTo: resultsShell.contentView.leadingAnchor),
            resultsTable.trailingAnchor.constraint(equalTo: resultsShell.contentView.trailingAnchor),
            card.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            card.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            cardBottom,
            cardStack.topAnchor.constraint(equalTo: card.contentView.topAnchor, constant: 18),
            cardStack.bottomAnchor.constraint(equalTo: card.contentView.bottomAnchor, constant: -18),
            cardStack.leadingAnchor.constraint(equalTo: card.contentView.leadingAnchor, constant: 18),
            cardStack.trailingAnchor.constraint(equalTo: card.contentView.trailingAnchor, constant: -18),
            caption.topAnchor.constraint(equalTo: closeButton.bottomAnchor, constant: 14),
            caption.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            caption.heightAnchor.constraint(equalToConstant: 36)
        ])
        card.layer.shadowColor = UIColor.black.cgColor
        card.contentView.backgroundColor = payload.tint.withAlphaComponent(payload.dark ? 0.35 : 0.04)
        searchShell.contentView.backgroundColor = payload.tint.withAlphaComponent(payload.dark ? 0.3 : 0.03)
        resultsShell.contentView.backgroundColor = payload.tint.withAlphaComponent(payload.dark ? 0.35 : 0.04)
        searchField.textColor = .label
        searchField.tintColor = payload.accent
    }

    private func layersMenu() -> UIMenu {
        let style = UIMenu(title: "Map", options: .displayInline, children: [
            UIAction(title: "Explore", image: UIImage(systemName: "map"), state: satellite ? .off : .on) { [weak self] _ in self?.setSatellite(false) },
            UIAction(title: "Satellite", image: UIImage(systemName: "globe.americas.fill"), state: satellite ? .on : .off) { [weak self] _ in self?.setSatellite(true) }
        ])
        let show = UIMenu(title: "Show", options: .displayInline, children: [
            UIAction(title: "My stamps", image: UIImage(systemName: "seal"), state: showStamps ? .on : .off) { [weak self] _ in self?.toggle(\.showStamps) },
            UIAction(title: "Bucket list", image: UIImage(systemName: "star"), state: showWishes ? .on : .off) { [weak self] _ in self?.toggle(\.showWishes) },
            UIAction(title: "Countries I've been", image: UIImage(systemName: "flag"), state: showCountries ? .on : .off) { [weak self] _ in self?.toggle(\.showCountries) }
        ])
        var go: [UIMenuElement] = [UIAction(title: "Show all my stamps", image: UIImage(systemName: "arrow.up.left.and.arrow.down.right")) { [weak self] _ in self?.fitAll(duration: 1.4) }]
        if map.showsUserLocation {
            go.append(UIAction(title: "Where I am", image: UIImage(systemName: "location")) { [weak self] _ in
                guard let self, let c = self.map.userLocation.location?.coordinate else { return }
                UIView.animate(withDuration: 1.4) { self.map.camera = MKMapCamera(lookingAtCenter: c, fromDistance: 6_000, pitch: 55, heading: 0) }
            })
        }
        return UIMenu(children: [style, show, UIMenu(title: "", options: .displayInline, children: go)])
    }

    private func setSatellite(_ on: Bool) {
        satellite = on
        map.preferredConfiguration = on ? MKHybridMapConfiguration(elevationStyle: .realistic) : explore()
        applyTint()
        layersButton.menu = layersMenu()
        setNeedsStatusBarAppearanceUpdate()
        haptic.impactOccurred(intensity: 0.5)
    }

    private func toggle(_ key: ReferenceWritableKeyPath<MapViewController, Bool>) {
        self[keyPath: key].toggle()
        map.removeAnnotations(stampAnnotations + wishAnnotations)
        if showStamps { map.addAnnotations(stampAnnotations) }
        if showWishes { map.addAnnotations(wishAnnotations) }
        map.removeOverlays(countryOverlays)
        if showCountries { map.addOverlays(countryOverlays, level: .aboveRoads) }
        layersButton.menu = layersMenu()
        haptic.impactOccurred(intensity: 0.4)
    }

    // MARK: Card

    private func setCard(_ views: [UIView], animated: Bool = true, quiet: Bool = false) {
        cardGeneration += 1
        let generation = cardGeneration
        let build = {
            self.cardStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
            views.forEach { self.cardStack.addArrangedSubview($0) }
            self.view.layoutIfNeeded()
        }
        guard animated else { build(); return }
        if quiet {
            // Same card, new details (a place name arriving): swap without the bounce.
            UIView.transition(with: card.contentView, duration: 0.2, options: .transitionCrossDissolve) { build() }
            return
        }
        UIView.animate(withDuration: 0.16, animations: {
            self.cardStack.alpha = 0
            self.card.transform = CGAffineTransform(translationX: 0, y: 12)
        }, completion: { _ in
            // A newer card was asked for while this one faded out: let that one win.
            guard generation == self.cardGeneration else { return }
            build()
            UIView.animate(withDuration: 0.5, delay: 0, usingSpringWithDamping: 0.78, initialSpringVelocity: 0.4) {
                self.cardStack.alpha = 1
                self.card.transform = .identity
            }
        })
    }

    private func label(_ text: String, size: CGFloat, weight: UIFont.Weight, color: UIColor = .label, rounded: Bool = false) -> UILabel {
        let l = UILabel()
        var font = UIFont.systemFont(ofSize: size, weight: weight)
        if rounded, let d = font.fontDescriptor.withDesign(.rounded) { font = UIFont(descriptor: d, size: size) }
        l.font = font
        l.textColor = color
        l.text = text
        l.numberOfLines = 2
        return l
    }

    private func pill(_ title: String, symbol: String, primary: Bool = false, action: @escaping () -> Void) -> UIButton {
        var config = primary ? UIButton.Configuration.filled() : UIButton.Configuration.gray()
        config.title = title
        config.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold))
        config.imagePadding = 6
        config.cornerStyle = .capsule
        config.buttonSize = .medium
        if primary {
            config.baseBackgroundColor = payload.accent
            config.baseForegroundColor = payload.accent.isDark ? .white : UIColor(red: 0.06, green: 0.1, blue: 0.2, alpha: 1)
        } else {
            config.baseForegroundColor = .label
        }
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { a in
            var a = a; a.font = UIFont.systemFont(ofSize: 15, weight: .semibold); return a
        }
        let b = UIButton(configuration: config, primaryAction: UIAction { _ in action() })
        return b
    }

    private func row(_ views: [UIView]) -> UIStackView {
        let s = UIStackView(arrangedSubviews: views)
        s.axis = .horizontal
        s.spacing = 8
        s.distribution = .fillProportionally
        return s
    }

    private func header(title: String, subtitle: String, image: UIImage? = nil, symbol: String? = nil, closable: Bool = true) -> UIView {
        let h = UIStackView()
        h.axis = .horizontal
        h.spacing = 12
        h.alignment = .center
        if let image {
            let iv = UIImageView(image: image)
            iv.contentMode = .scaleAspectFit
            iv.widthAnchor.constraint(equalToConstant: 56).isActive = true
            iv.heightAnchor.constraint(equalToConstant: 56).isActive = true
            h.addArrangedSubview(iv)
        } else if let symbol {
            let box = UIView()
            box.backgroundColor = payload.accent.withAlphaComponent(0.18)
            box.layer.cornerRadius = 14
            let iv = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold)))
            iv.tintColor = payload.accent
            iv.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(iv)
            NSLayoutConstraint.activate([box.widthAnchor.constraint(equalToConstant: 48), box.heightAnchor.constraint(equalToConstant: 48),
                                         iv.centerXAnchor.constraint(equalTo: box.centerXAnchor), iv.centerYAnchor.constraint(equalTo: box.centerYAnchor)])
            h.addArrangedSubview(box)
        }
        let text = UIStackView(arrangedSubviews: [label(title, size: 21, weight: .bold, rounded: true), label(subtitle, size: 14, weight: .medium, color: .secondaryLabel)])
        text.axis = .vertical
        text.spacing = 2
        h.addArrangedSubview(text)
        if closable {
            let x = UIButton(type: .system)
            x.setImage(UIImage(systemName: "xmark.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 24)), for: .normal)
            x.tintColor = .tertiaryLabel
            x.addAction(UIAction { [weak self] _ in self?.clearSelection() }, for: .touchUpInside)
            x.setContentHuggingPriority(.required, for: .horizontal)
            h.addArrangedSubview(x)
        }
        return h
    }

    private func showSummary(animated: Bool = true) {
        let s = payload.stamps.count, c = payload.visited.count, w = payload.wishes.count
        let title = s == 0 ? "Your map is waiting" : "\(s) \(s == 1 ? "stamp" : "stamps") · \(c) \(c == 1 ? "country" : "countries")"
        let sub = s == 0 ? "Hold anywhere on the map to stamp it or save it for later." : (w > 0 ? "\(w) on your bucket list · hold anywhere to add more" : "Hold anywhere to stamp a place or save it for later")
        var views: [UIView] = [header(title: title, subtitle: sub, symbol: "globe.europe.africa.fill", closable: false)]
        if s > 1 {
            views.append(pill("Replay my travels", symbol: "play.fill", primary: true) { [weak self] in self?.startReplay() })
        }
        setCard(views, animated: animated)
    }

    private func clearSelection() {
        map.selectedAnnotations.forEach { map.deselectAnnotation($0, animated: true) }
        if let d = drop { map.removeAnnotation(d); drop = nil }
        showSummary()
    }

    private struct Place {
        var name: String
        var subtitle: String
        var cc: String
        var coordinate: CLLocationCoordinate2D
        var item: MKMapItem?
        var symbol = "mappin"
    }

    private func showPlace(_ p: Place, quiet: Bool = false) {
        var actions: [UIView] = [
            pill("Stamp it", symbol: "seal.fill", primary: true) { [weak self] in self?.act("stamp", p) },
            pill("Bucket list", symbol: "star") { [weak self] in self?.addWish(p) }
        ]
        let more = UIButton(type: .system)
        more.setImage(UIImage(systemName: "ellipsis", withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .bold)), for: .normal)
        more.tintColor = .label
        more.backgroundColor = UIColor.tertiarySystemFill
        more.layer.cornerRadius = 17
        more.widthAnchor.constraint(equalToConstant: 44).isActive = true
        more.showsMenuAsPrimaryAction = true
        let item = p.item ?? { let i = MKMapItem(placemark: MKPlacemark(coordinate: p.coordinate)); i.name = p.name; return i }()
        more.menu = UIMenu(children: [
            UIAction(title: "Look Around", image: UIImage(systemName: "binoculars")) { [weak self] _ in self?.lookAround(p.coordinate) },
            UIAction(title: "Open in Maps", image: UIImage(systemName: "map")) { _ in _ = item.openInMaps(launchOptions: nil) },
            UIAction(title: "Directions", image: UIImage(systemName: "arrow.triangle.turn.up.right.diamond")) { _ in
                _ = item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDefault])
            }
        ])
        actions.append(more)
        setCard([header(title: p.name, subtitle: p.subtitle, symbol: p.symbol), row(actions)], quiet: quiet)
    }

    private func showStamp(_ a: StampAnnotation) {
        let s = a.stamp
        setCard([
            header(title: s.place, subtitle: s.label, image: s.image),
            row([pill("Open stamp", symbol: "book.closed.fill", primary: true) { [weak self] in
                    let handler = self?.onAction
                    self?.dismissThen { handler?("open", ["id": s.id], { _ in }) }
                 },
                 pill("Look Around", symbol: "binoculars") { [weak self] in self?.lookAround(s.coordinate) }])
        ])
    }

    private func showWish(_ a: WishAnnotation) {
        let w = a.wish
        setCard([
            header(title: w.place, subtitle: "On your bucket list" + (payload.countryNames[w.cc].map { " · \($0)" } ?? ""), symbol: "star.fill"),
            row([pill("I've been!", symbol: "seal.fill", primary: true) { [weak self] in
                    self?.act("stamp", Place(name: w.place, subtitle: "", cc: w.cc, coordinate: w.coordinate, item: nil))
                 },
                 pill("Remove", symbol: "star.slash") { [weak self] in self?.removeWish(a) }])
        ])
    }

    // MARK: Actions

    private func dismissThen(_ then: @escaping () -> Void) {
        replaying = false
        dismiss(animated: true) { then() }
    }

    private func act(_ type: String, _ p: Place) {
        haptic.impactOccurred()
        let data: [String: Any] = ["place": p.name, "cc": p.cc, "lat": p.coordinate.latitude, "lon": p.coordinate.longitude]
        let handler = onAction
        dismissThen { handler?(type, data, { _ in }) }
    }

    private func addWish(_ p: Place) {
        let data: [String: Any] = ["place": p.name, "cc": p.cc, "lat": p.coordinate.latitude, "lon": p.coordinate.longitude]
        onAction?("wish", data) { [weak self] result in
            guard let self else { return }
            let id = ((result as? [String: Any])?["id"] as? String) ?? UUID().uuidString
            let wish = MapWish(id: id, place: p.name, cc: p.cc, coordinate: p.coordinate)
            if !self.wishAnnotations.contains(where: { $0.wish.id == id }) {
                let a = WishAnnotation(wish)
                self.wishAnnotations.append(a)
                self.payload.wishes.append(wish)
                if let d = self.drop { self.map.removeAnnotation(d); self.drop = nil }
                if self.showWishes { self.map.addAnnotation(a) }
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            self.flash("\(p.name) is on your bucket list")
            self.showSummary()
        }
    }

    private func removeWish(_ a: WishAnnotation) {
        onAction?("unwish", ["id": a.wish.id]) { [weak self] _ in
            guard let self else { return }
            self.map.removeAnnotation(a)
            self.wishAnnotations.removeAll { $0 === a }
            self.payload.wishes.removeAll { $0.id == a.wish.id }
            self.haptic.impactOccurred(intensity: 0.6)
            self.showSummary()
        }
    }

    private func lookAround(_ c: CLLocationCoordinate2D) {
        MKLookAroundSceneRequest(coordinate: c).getSceneWithCompletionHandler { [weak self] scene, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                guard let scene else { self.flash("Look Around isn't available here"); return }
                let vc = MKLookAroundViewController(scene: scene)
                vc.modalPresentationStyle = .fullScreen
                self.present(vc, animated: true)
            }
        }
    }

    private func flash(_ text: String) {
        caption.text = text
        caption.layer.removeAllAnimations()
        UIView.animate(withDuration: 0.25) { self.caption.alpha = 1 }
        UIView.animate(withDuration: 0.4, delay: 2.2, options: []) { self.caption.alpha = 0 }
    }

    @objc private func close() {
        replaying = false
        dismiss(animated: true)
    }

    @objc private func mapTapped() {
        if searchField.isFirstResponder { searchField.resignFirstResponder() }
    }

    @objc private func longPress(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began else { return }
        stopReplay()
        haptic.impactOccurred()
        let coordinate = map.convert(g.location(in: map), toCoordinateFrom: map)
        if let d = drop { map.removeAnnotation(d) }
        let d = DropAnnotation(coordinate)
        drop = d
        map.addAnnotation(d)
        showPlace(Place(name: "Dropped pin", subtitle: "Finding this place…", cc: "", coordinate: coordinate, item: nil))
        var resolved = false
        let finish: (CLPlacemark?) -> Void = { [weak self] m in
            guard let self, !resolved, self.drop === d else { return }
            resolved = true
            let ocean = m?.ocean ?? m?.inlandWater
            let name = m?.locality ?? m?.subAdministrativeArea ?? m?.areasOfInterest?.first ?? ocean ?? m?.administrativeArea ?? m?.country ?? String(format: "%.3f°, %.3f°", coordinate.latitude, coordinate.longitude)
            let sub = [m?.subLocality, m?.administrativeArea, m?.country].compactMap { $0 }.filter { $0 != name }.joined(separator: ", ")
            var item: MKMapItem?
            if let m { item = MKMapItem(placemark: MKPlacemark(placemark: m)); item?.name = name }
            self.showPlace(Place(name: name, subtitle: sub.isEmpty ? "Dropped pin" : sub, cc: m?.isoCountryCode ?? "", coordinate: coordinate, item: item), quiet: true)
        }
        if geocoder.isGeocoding { geocoder.cancelGeocode() }
        // A fresh geocoder each time: a cancelled one can drop the next answer.
        let lookup = CLGeocoder()
        pinGeocoder = lookup
        lookup.reverseGeocodeLocation(CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude),
                                      preferredLocale: Locale(identifier: "en_CA")) { marks, _ in
            DispatchQueue.main.async { finish(marks?.first) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { finish(nil) }
    }

    // MARK: Replay

    private func startReplay() {
        guard payload.stamps.count > 1 else { return }
        replaying = true
        replayIndex = 0
        map.removeOverlays(routeOverlays)
        routeOverlays = []
        map.selectedAnnotations.forEach { map.deselectAnnotation($0, animated: false) }
        setCard([header(title: "Replaying your travels", subtitle: "Tap stop any time", symbol: "airplane", closable: false),
                 pill("Stop", symbol: "stop.fill") { [weak self] in self?.stopReplay() }])
        hop()
    }

    private func stopReplay() {
        guard replaying else { return }
        replaying = false
        UIView.animate(withDuration: 0.3) { self.caption.alpha = 0 }
        showSummary()
    }

    private func hop() {
        guard replaying else { return }
        let stamps = payload.stamps
        guard replayIndex < stamps.count else {
            replaying = false
            UIView.animate(withDuration: 0.3) { self.caption.alpha = 0 }
            fitAll(duration: 2.0)
            showSummary()
            return
        }
        let s = stamps[replayIndex]
        let prev = replayIndex > 0 ? stamps[replayIndex - 1].coordinate : nil
        let land = MKMapCamera(lookingAtCenter: s.coordinate, fromDistance: 350_000, pitch: 50, heading: 0)
        let arrive = { [weak self] in
            guard let self, self.replaying else { return }
            if let prev {
                let line = MKGeodesicPolyline(coordinates: [prev, s.coordinate], count: 2)
                self.routeOverlays.append(line)
                self.map.addOverlay(line, level: .aboveLabels)
            }
            self.caption.text = "  \(s.place)  ·  \(s.label)  "
            UIView.animate(withDuration: 0.25) { self.caption.alpha = 1 }
            if let a = self.stampAnnotations.first(where: { $0.stamp.id == s.id }) { self.map.selectAnnotation(a, animated: true) }
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [weak self] in
                guard let self, self.replaying else { return }
                self.map.selectedAnnotations.forEach { self.map.deselectAnnotation($0, animated: true) }
                self.replayIndex += 1
                self.hop()
            }
        }
        if let prev {
            let km = CLLocation(latitude: prev.latitude, longitude: prev.longitude).distance(from: CLLocation(latitude: s.coordinate.latitude, longitude: s.coordinate.longitude)) / 1000
            if km < 150 {
                UIView.animate(withDuration: 1.2, delay: 0, options: .curveEaseInOut, animations: { self.map.camera = land }, completion: { _ in arrive() })
                return
            }
            // Lift off, cross the map high up, then come down.
            let mid = MKMapPoint(x: (MKMapPoint(prev).x + MKMapPoint(s.coordinate).x) / 2, y: (MKMapPoint(prev).y + MKMapPoint(s.coordinate).y) / 2).coordinate
            let high = MKMapCamera(lookingAtCenter: mid, fromDistance: min(22_000_000, max(1_500_000, km * 2_600)), pitch: 0, heading: 0)
            UIView.animate(withDuration: 1.1, delay: 0, options: .curveEaseIn, animations: { self.map.camera = high }, completion: { _ in
                UIView.animate(withDuration: 1.2, delay: 0, options: .curveEaseOut, animations: { self.map.camera = land }, completion: { _ in arrive() })
            })
        } else {
            UIView.animate(withDuration: 1.8, delay: 0, options: .curveEaseInOut, animations: { self.map.camera = land }, completion: { _ in arrive() })
        }
    }

    // MARK: Search

    @objc private func searchChanged() {
        let q = searchField.text ?? ""
        if q.trimmingCharacters(in: .whitespaces).isEmpty {
            results = []
            resultsTable.reloadData()
            setResults(visible: false)
        } else {
            completer.region = map.region
            completer.queryFragment = q
        }
    }

    private func setResults(visible: Bool) {
        if visible == !resultsShell.isHidden { return }
        if visible { resultsShell.isHidden = false; resultsShell.alpha = 0 }
        UIView.animate(withDuration: 0.22, animations: { self.resultsShell.alpha = visible ? 1 : 0 }, completion: { _ in
            if !visible { self.resultsShell.isHidden = true }
        })
    }

    private func runSearch(_ request: MKLocalSearch.Request) {
        searchField.resignFirstResponder()
        setResults(visible: false)
        MKLocalSearch(request: request).start { [weak self] response, _ in
            guard let self, let item = response?.mapItems.first else { self?.flash("Couldn't find that place"); return }
            let c = item.placemark.coordinate
            if let d = self.drop { self.map.removeAnnotation(d) }
            let d = DropAnnotation(c)
            self.drop = d
            self.map.addAnnotation(d)
            let isCity = item.pointOfInterestCategory == nil
            UIView.animate(withDuration: 1.6, delay: 0, options: .curveEaseInOut) {
                self.map.camera = MKMapCamera(lookingAtCenter: c, fromDistance: isCity ? 60_000 : 2_500, pitch: isCity ? 30 : 55, heading: 0)
            }
            let sub = [item.placemark.locality, item.placemark.country].compactMap { $0 }.filter { $0 != item.name }.joined(separator: ", ")
            self.showPlace(Place(name: item.name ?? "Place", subtitle: sub, cc: item.placemark.isoCountryCode ?? "", coordinate: c, item: item))
        }
    }
}

// MARK: - Map delegate

extension MapViewController: MKMapViewDelegate, UIGestureRecognizerDelegate {
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
        switch annotation {
        case is StampAnnotation:
            return mapView.dequeueReusableAnnotationView(withIdentifier: StampAnnotationView.reuse, for: annotation)
        case let cluster as MKClusterAnnotation:
            if cluster.memberAnnotations.first is StampAnnotation {
                return mapView.dequeueReusableAnnotationView(withIdentifier: StampClusterView.reuse, for: annotation)
            }
            let v = MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: "wishCluster")
            v.markerTintColor = payload.accent
            v.glyphText = "\(cluster.memberAnnotations.count)"
            return v
        case is WishAnnotation:
            let v = (mapView.dequeueReusableAnnotationView(withIdentifier: "wish") as? MKMarkerAnnotationView) ?? MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: "wish")
            v.annotation = annotation
            v.markerTintColor = payload.accent
            v.glyphImage = UIImage(systemName: "star.fill")
            v.clusteringIdentifier = "wish"
            v.displayPriority = .defaultHigh
            return v
        case is DropAnnotation:
            let v = MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: "drop")
            v.markerTintColor = .systemRed
            v.animatesWhenAdded = true
            v.displayPriority = .required
            return v
        default:
            return nil
        }
    }

    func mapView(_ mapView: MKMapView, didAdd views: [MKAnnotationView]) {
        for (i, v) in views.enumerated() where v is StampAnnotationView || v is StampClusterView {
            v.alpha = 0
            v.transform = CGAffineTransform(scaleX: 0.3, y: 0.3).rotated(by: -0.3)
            UIView.animate(withDuration: 0.6, delay: 0.05 + Double(i % 24) * 0.03, usingSpringWithDamping: 0.6, initialSpringVelocity: 0.8) {
                v.alpha = 1
                v.transform = .identity
            }
        }
    }

    func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
        if let line = overlay as? MKPolyline {
            let r = MKPolylineRenderer(polyline: line)
            r.strokeColor = payload.accent
            r.lineWidth = 3
            r.lineCap = .round
            r.lineDashPattern = [2, 7]
            return r
        }
        if let tint = overlay as? TintOverlay {
            let r = MKPolygonRenderer(polygon: tint)
            r.fillColor = tint.color
            r.lineWidth = 0
            r.blendMode = tint.blend
            return r
        }
        if let multi = overlay as? MKMultiPolygon {
            let r = MKMultiPolygonRenderer(multiPolygon: multi)
            r.fillColor = payload.accent.withAlphaComponent(0.2)
            r.strokeColor = payload.accent.withAlphaComponent(0.85)
            r.lineWidth = 1.2
            return r
        }
        if let poly = overlay as? MKPolygon {
            let r = MKPolygonRenderer(polygon: poly)
            r.fillColor = payload.accent.withAlphaComponent(0.2)
            r.strokeColor = payload.accent.withAlphaComponent(0.85)
            r.lineWidth = 1.2
            return r
        }
        return MKOverlayRenderer(overlay: overlay)
    }

    func mapView(_ mapView: MKMapView, didSelect annotation: MKAnnotation) {
        if replaying { return }
        UISelectionFeedbackGenerator().selectionChanged()
        switch annotation {
        case let a as StampAnnotation:
            showStamp(a)
        case let a as WishAnnotation:
            showWish(a)
        case let cluster as MKClusterAnnotation:
            mapView.deselectAnnotation(cluster, animated: false)
            mapView.showAnnotations(cluster.memberAnnotations, animated: true)
        case let feature as MKMapFeatureAnnotation:
            showPlace(Place(name: feature.title ?? "Place", subtitle: "Loading…", cc: "", coordinate: feature.coordinate, item: nil, symbol: "mappin.and.ellipse"))
            MKMapItemRequest(mapFeatureAnnotation: feature).getMapItem { [weak self] item, _ in
                guard let self, let item else { return }
                let sub = [item.placemark.locality, item.placemark.country].compactMap { $0 }.filter { $0 != item.name }.joined(separator: ", ")
                self.showPlace(Place(name: item.name ?? feature.title ?? "Place", subtitle: sub, cc: item.placemark.isoCountryCode ?? "",
                                     coordinate: feature.coordinate, item: item, symbol: "mappin.and.ellipse"))
            }
        default:
            break
        }
    }

    func mapView(_ mapView: MKMapView, didDeselect annotation: MKAnnotation) {
        guard !replaying else { return }
        DispatchQueue.main.async {
            if mapView.selectedAnnotations.isEmpty && self.drop == nil { self.showSummary() }
        }
    }
}

// MARK: - Search field and results

extension MapViewController: UITextFieldDelegate, MKLocalSearchCompleterDelegate, UITableViewDataSource, UITableViewDelegate {
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        let q = textField.text ?? ""
        guard !q.isEmpty else { return false }
        let r = MKLocalSearch.Request()
        r.naturalLanguageQuery = q
        r.region = map.region
        runSearch(r)
        return true
    }

    func textFieldDidBeginEditing(_ textField: UITextField) {
        stopReplay()
        if !results.isEmpty { setResults(visible: true) }
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        results = Array(completer.results.prefix(8))
        resultsTable.reloadData()
        setResults(visible: !results.isEmpty && searchField.isFirstResponder)
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {}

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { results.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "r") ?? UITableViewCell(style: .subtitle, reuseIdentifier: "r")
        let r = results[indexPath.row]
        cell.backgroundColor = .clear
        cell.textLabel?.text = r.title
        cell.textLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        cell.detailTextLabel?.text = r.subtitle
        cell.detailTextLabel?.textColor = .secondaryLabel
        cell.imageView?.image = UIImage(systemName: "mappin.circle.fill")
        cell.imageView?.tintColor = payload.accent
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        searchField.text = results[indexPath.row].title
        runSearch(MKLocalSearch.Request(completion: results[indexPath.row]))
    }
}

/// A label with room around its text, for the caption chip.
final class PaddedLabel: UILabel {
    override var intrinsicContentSize: CGSize {
        let s = super.intrinsicContentSize
        return CGSize(width: s.width + 28, height: s.height + 14)
    }
}
