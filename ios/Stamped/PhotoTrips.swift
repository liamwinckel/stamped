import Foundation
import Photos
import CoreLocation
import UIKit

/// Finds trips in the photo library from each photo's location and date.
/// Only the metadata is read to find trips; a picture is loaded only when
/// the page asks for one (a thumbnail in the list, or the photo for a stamp).
final class PhotoTrips {
    static let openRequest = Notification.Name("StampedOpenFindTrips")
    private static let openKey = "photoTrips.open"

    /// Called by the Siri shortcut: remember the request and tell the app.
    static func requestOpen() {
        UserDefaults.standard.set(true, forKey: openKey)
        NotificationCenter.default.post(name: openRequest, object: nil)
    }
    /// True once if the Siri shortcut asked for the trip finder.
    static func takeOpenRequest() -> Bool {
        guard UserDefaults.standard.bool(forKey: openKey) else { return false }
        UserDefaults.standard.set(false, forKey: openKey)
        return true
    }

    private let queue = DispatchQueue(label: "stamped.phototrips", qos: .userInitiated)
    private let geocoder = CLGeocoder()
    private var names: [String: [String: String]]
    private let imageManager = PHImageManager.default()

    init() {
        names = (UserDefaults.standard.dictionary(forKey: "photoTrips.names") as? [String: [String: String]]) ?? [:]
    }

    // MARK: Permission

    func authorize(_ completion: @escaping (String) -> Void) {
        let finish: (PHAuthorizationStatus) -> Void = { status in
            DispatchQueue.main.async {
                switch status {
                case .authorized: completion("ok")
                case .limited: completion("limited")
                case .notDetermined: completion("notDetermined")
                default: completion("denied")
                }
            }
        }
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .notDetermined {
            PHPhotoLibrary.requestAuthorization(for: .readWrite, handler: finish)
        } else {
            finish(status)
        }
    }

    // MARK: Scan

    private struct Point {
        let lat: Double, lon: Double, time: Date, id: String, favorite: Bool
        var location: CLLocation { CLLocation(latitude: lat, longitude: lon) }
    }

    /// `home` is the person's home city from the page, if they set one.
    /// `deep` looks harder: single-photo places and short trips count too.
    func scan(home: CLLocationCoordinate2D?, deep: Bool = false, _ completion: @escaping ([String: Any]) -> Void) {
        authorize { [weak self] status in
            guard let self else { return }
            guard status == "ok" || status == "limited" else { completion(["status": status]); return }
            self.queue.async {
                let points = self.loadPoints()
                let trips = self.findTrips(points, home: home, deep: deep)
                self.nameStops(trips) { named in
                    completion(["status": status, "scanned": points.count, "trips": named])
                }
            }
        }
    }

    private func loadPoints() -> [Point] {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        let assets = PHAsset.fetchAssets(with: options)
        var points: [Point] = []
        points.reserveCapacity(assets.count)
        assets.enumerateObjects { asset, _, _ in
            guard let loc = asset.location, let date = asset.creationDate else { return }
            let c = loc.coordinate
            guard CLLocationCoordinate2DIsValid(c), !(c.latitude == 0 && c.longitude == 0) else { return }
            // Screenshots and saved images carry no trip.
            if asset.mediaSubtypes.contains(.photoScreenshot) { return }
            points.append(Point(lat: c.latitude, lon: c.longitude, time: date, id: asset.localIdentifier, favorite: asset.isFavorite))
        }
        return points
    }

    /// Photos farther than this from home count as being away.
    private static let awayKm = 100.0
    /// Photos within this distance of each other on one trip are one place.
    private static let stopKm = 100.0

    private let dayFormat: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    private func dayKey(_ d: Date) -> String { dayFormat.string(from: d) }

    private struct Cell { var days = Set<String>(); var lat = 0.0; var lon = 0.0; var n = 0
        mutating func add(_ p: Point, _ day: String) { days.insert(day); lat += p.lat; lon += p.lon; n += 1 }
        var center: CLLocation { CLLocation(latitude: lat / Double(n), longitude: lon / Double(n)) }
    }

    /// Where the person lives, estimated from their photos:
    /// - for each year, the ~25 km area with photos on the most days;
    /// - right now, the busiest area of the last four months;
    /// - over all time, the busiest area (only if no year has a clear home);
    /// - plus the home city set in the app.
    /// Anything within 100 km of any of these is home turf, not a trip, so
    /// regular spots near home (the gym, the in-laws, the cottage up the road)
    /// stop showing up in favour of real trips.
    private struct Homes { var byYear: [Int: CLLocation] = [:]; var always: [CLLocation] = [] }
    private func homes(_ points: [Point], fallback: CLLocationCoordinate2D?) -> Homes {
        let cal = Calendar.current
        var cells: [Int: [String: Cell]] = [:]
        var all: [String: Cell] = [:]
        var recent: [String: Cell] = [:]
        let recentFrom = Date().addingTimeInterval(-120 * 86400)
        for p in points {
            let key = "\(Int((p.lat * 4).rounded())),\(Int((p.lon * 4).rounded()))"
            let year = cal.component(.year, from: p.time)
            let day = dayKey(p.time)
            cells[year, default: [:]][key, default: Cell()].add(p, day)
            all[key, default: Cell()].add(p, day)
            if p.time > recentFrom { recent[key, default: Cell()].add(p, day) }
        }
        var h = Homes()
        for (year, yc) in cells {
            if let best = yc.values.max(by: { $0.days.count < $1.days.count }), best.days.count >= 8 {
                h.byYear[year] = best.center
            }
        }
        if let now = recent.values.max(by: { $0.days.count < $1.days.count }), now.days.count >= 4 { h.always.append(now.center) }
        // The all-time busiest area only stands in when no year has a clear home,
        // so a place you've moved away from can still count as a trip.
        if h.byYear.isEmpty, let ever = all.values.max(by: { $0.days.count < $1.days.count }), ever.days.count >= 20 { h.always.append(ever.center) }
        if let fallback { h.always.append(CLLocation(latitude: fallback.latitude, longitude: fallback.longitude)) }
        return h
    }

    private func nearHome(_ p: Point, _ h: Homes, year: Int) -> Bool {
        let loc = p.location
        if let y = h.byYear[year] ?? nearestYear(h, year), loc.distance(from: y) / 1000 < Self.awayKm { return true }
        return h.always.contains { loc.distance(from: $0) / 1000 < Self.awayKm }
    }
    private func nearestYear(_ h: Homes, _ year: Int) -> CLLocation? {
        guard let y = h.byYear.keys.min(by: { abs($0 - year) < abs($1 - year) }) else { return nil }
        return h.byYear[y]
    }

    private struct Stop { var points: [Point]; var lat: Double; var lon: Double }

    private func findTrips(_ points: [Point], home: CLLocationCoordinate2D?, deep: Bool) -> [[Stop]] {
        guard !points.isEmpty else { return [] }
        let h = homes(points, fallback: home)
        let cal = Calendar.current
        var trips: [[Point]] = []
        var current: [Point] = []
        let gap: TimeInterval = (deep ? 4 : 3) * 86400
        for p in points {
            let year = cal.component(.year, from: p.time)
            if nearHome(p, h, year: year) {
                if !current.isEmpty { trips.append(current); current = [] }
                continue
            }
            if let last = current.last, p.time.timeIntervalSince(last.time) > gap {
                trips.append(current); current = []
            }
            current.append(p)
        }
        if !current.isEmpty { trips.append(current) }

        // Join trips split by a stray photo near home (a day back, or a shared
        // photo from home) when they're within two days and in the same area.
        var joined: [[Point]] = []
        for t in trips {
            if let last = joined.last, let end = last.last?.time, let start = t.first?.time,
               start.timeIntervalSince(end) < 2 * 86400,
               Self.mean(last).distance(from: Self.mean(t)) / 1000 < Self.stopKm {
                joined[joined.count - 1] = last + t
            } else {
                joined.append(t)
            }
        }
        trips = joined

        var out: [[Stop]] = []
        for trip in trips where trip.count >= (deep ? 2 : 3) {
            var stops: [Stop] = []
            for p in trip {
                if let i = stops.firstIndex(where: { CLLocation(latitude: $0.lat, longitude: $0.lon).distance(from: p.location) / 1000 < Self.stopKm }) {
                    stops[i].points.append(p)
                    let n = Double(stops[i].points.count)
                    stops[i].lat += (p.lat - stops[i].lat) / n
                    stops[i].lon += (p.lon - stops[i].lon) / n
                } else {
                    stops.append(Stop(points: [p], lat: p.lat, lon: p.lon))
                }
            }
            // Drop pass-through spots (a photo or two at an airport or on the road).
            // Drop pass-through spots, then centre each place on where most
            // of its photos were taken (so it's named after the town, not a midpoint).
            let kept = stops.filter { $0.points.count >= (deep ? 1 : 2) }.map(Self.recentre)
            if !kept.isEmpty { out.append(kept.sorted { $0.points[0].time < $1.points[0].time }) }
        }
        return Array(out.reversed()) // newest first
    }

    private static func mean(_ points: [Point]) -> CLLocation {
        let n = Double(max(points.count, 1))
        return CLLocation(latitude: points.reduce(0) { $0 + $1.lat } / n, longitude: points.reduce(0) { $0 + $1.lon } / n)
    }

    private static func recentre(_ stop: Stop) -> Stop {
        var cells: [String: [Point]] = [:]
        for p in stop.points { cells["\(Int((p.lat * 10).rounded())),\(Int((p.lon * 10).rounded()))", default: []].append(p) }
        guard let busiest = cells.values.max(by: { $0.count < $1.count }) else { return stop }
        let c = mean(busiest)
        var out = stop
        out.lat = c.coordinate.latitude
        out.lon = c.coordinate.longitude
        return out
    }

    /// Up to 12 photos to choose from for a place: favourites first, then
    /// photos spread evenly across the visit.
    private static func choices(_ points: [Point]) -> [String] {
        var ids: [String] = []
        for p in points where p.favorite && ids.count < 6 { ids.append(p.id) }
        let want = 12 - ids.count
        if want > 0 {
            let step = max(1, points.count / want)
            var i = step / 2
            while i < points.count && ids.count < 12 {
                if !ids.contains(points[i].id) { ids.append(points[i].id) }
                i += step
            }
        }
        return ids
    }

    // MARK: Place names

    private func cacheKey(_ lat: Double, _ lon: Double) -> String {
        String(format: "%.1f,%.1f", lat, lon)
    }

    private func nameStops(_ trips: [[Stop]], _ completion: @escaping ([[String: Any]]) -> Void) {
        // Apple's geocoder allows about 50 lookups a minute; the rest are named
        // by the page from its own city list and looked up on a later scan.
        var todo: [(Double, Double)] = []
        var queued = Set<String>()
        for trip in trips { for s in trip {
            let k = cacheKey(s.lat, s.lon)
            if names[k] == nil, !queued.contains(k), todo.count < 40 { queued.insert(k); todo.append((s.lat, s.lon)) }
        } }
        geocodeNext(todo) { [weak self] in
            guard let self else { return }
            let result: [[String: Any]] = trips.map { trip in
                let stops: [[String: Any]] = trip.map { s in
                    let pick = s.points.first(where: { $0.favorite }) ?? s.points[s.points.count / 2]
                    var d: [String: Any] = [
                        "lat": s.lat, "lon": s.lon,
                        "start": self.dayKey(s.points.first!.time),
                        "end": self.dayKey(s.points.last!.time),
                        "photos": s.points.count,
                        "asset": pick.id,
                        "assets": Self.choices(s.points)
                    ]
                    if let n = self.names[self.cacheKey(s.lat, s.lon)] {
                        if let v = n["place"], !v.isEmpty { d["place"] = v }
                        if let v = n["cc"], !v.isEmpty { d["cc"] = v }
                        if let v = n["country"], !v.isEmpty { d["country"] = v }
                    }
                    return d
                }
                let all = trip.flatMap { $0.points }.sorted { $0.time < $1.time }
                return ["start": self.dayKey(all.first!.time), "end": self.dayKey(all.last!.time), "stops": stops]
            }
            DispatchQueue.main.async { completion(result) }
        }
    }

    private func geocodeNext(_ todo: [(Double, Double)], done: @escaping () -> Void) {
        guard let first = todo.first else {
            UserDefaults.standard.set(names, forKey: "photoTrips.names")
            done(); return
        }
        let (lat, lon) = first
        let rest = Array(todo.dropFirst())
        geocoder.reverseGeocodeLocation(CLLocation(latitude: lat, longitude: lon)) { [weak self] marks, error in
            guard let self else { return }
            self.queue.async {
                if let m = marks?.first {
                    let place = m.locality ?? m.subAdministrativeArea ?? m.areasOfInterest?.first ?? m.administrativeArea ?? m.name ?? ""
                    self.names[self.cacheKey(lat, lon)] = ["place": place, "cc": m.isoCountryCode ?? "", "country": m.country ?? ""]
                }
                // Throttled: stop now and name the rest next time.
                if let e = error as? CLError, e.code == .network { UserDefaults.standard.set(self.names, forKey: "photoTrips.names"); done(); return }
                self.geocodeNext(rest, done: done)
            }
        }
    }

    // MARK: Pictures

    /// A JPEG data URL of one photo, at most `max` pixels on the long side.
    func image(id: String, max: CGFloat, _ completion: @escaping (String?) -> Void) {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { completion(nil); return }
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        let scale = min(1, max / CGFloat(Swift.max(asset.pixelWidth, asset.pixelHeight, 1)))
        let size = CGSize(width: CGFloat(asset.pixelWidth) * scale, height: CGFloat(asset.pixelHeight) * scale)
        imageManager.requestImage(for: asset, targetSize: size, contentMode: .aspectFit, options: options) { image, _ in
            guard let image else { completion(nil); return }
            DispatchQueue.global(qos: .userInitiated).async {
                let data = image.jpegData(compressionQuality: max > 600 ? 0.82 : 0.7)
                let url = data.map { "data:image/jpeg;base64," + $0.base64EncodedString() }
                DispatchQueue.main.async { completion(url) }
            }
        }
    }
}
