import CoreGraphics
import Foundation

/// What swipes taught about one key on one key plane: weighted sums of where the path was,
/// measured from the key's drawn centre in key pitches, when that key was meant.
///
/// `n`, `x`, `y` give the mean and `xx`, `yy`, `xy` the scatter about it. A touch-down, a
/// lift and a turn all count on the one scale, as they are: that is the scale the bundled
/// table's keys are in (`ios/scripts/fit-swipe-gaussians.py` fits each key to those same
/// three kinds of point, pooled), so someone who swipes as the table says people do
/// teaches the map the table's own keys, and the decoder reads them as it always did. How
/// much wider than a key's spread a swipe's ends land is the decoder's own to say
/// (`SwipeDecoder.applyAnisotropicEndpointCosts`), for the table's keys and these alike.
nonisolated struct SwipeMapKeyStats: Codable, Equatable, Sendable {
    var n = 0.0
    var x = 0.0
    var y = 0.0
    var xx = 0.0
    var yy = 0.0
    var xy = 0.0

    mutating func add(_ o: SwipeMapObservation) {
        let w = o.weight
        n += w
        x += w * o.dx
        y += w * o.dy
        xx += w * o.dx * o.dx
        yy += w * o.dy * o.dy
        xy += w * o.dx * o.dy
        // A touch taken back (`SwipeMapModel.unlearn`) may leave nothing.
        if n <= 1e-9 { self = SwipeMapKeyStats() }
        // Old swipes fade once a key has plenty, so the map follows a grip that changes.
        if n > SwipeMapModel.keyWeightLimit {
            let keep = SwipeMapModel.keyWeightLimit / n
            n *= keep; x *= keep; y *= keep
            xx *= keep; yy *= keep; xy *= keep
        }
    }
}

/// One key plane's map as the swipe decoder reads it (`SwipeDecoder.personal`): each key's
/// own position and size, the bundled table's (or a neutral key's) moved by what was learned.
nonisolated struct SwipeMapProfile: Equatable, Sendable {
    var keys: [Character: SwipeMapKeyStats]

    func gaussian(for key: Character, prior: SwipeDecoder.KeyGaussian?) -> SwipeDecoder.KeyGaussian {
        SwipeMapModel.gaussian(prior: prior ?? SwipeMapModel.neutral, stats: keys[key])
    }
}

/// The swipe map: for each key plane (a screen, a way up, a layout), where your swipes pass
/// each key and how widely. Learned from swipes only, and read by swipes only: taps have
/// their own learning (Learn how I type, Adaptive touch) and neither reads the other's.
/// Only these numbers are kept: no word, no path.
nonisolated struct SwipeMapModel: Codable, Equatable, Sendable {
    struct Plane: Codable, Equatable, Sendable {
        var key: UInt64
        /// By the key's letter.
        var keys: [String: SwipeMapKeyStats] = [:]
        /// Swipes learned from on this plane.
        var swipes = 0
        var lastUsed: TimeInterval = 0
        /// How much better the map explained each of the last swipes than the keys as they
        /// were before it, in nats a touch, measured before the swipe was learned.
        var gains: [Float] = []
        /// False while those gains say the map reads this plane's swipes worse.
        var engaged = true

        var weight: Double { keys.values.reduce(0) { $0 + $1.n } }
    }

    /// 2: a key's scatter is kept as it is. Version 1 divided each touch's by its kind's
    /// spread, which sized every key about a quarter narrower than the table's as it
    /// learned, for anyone; a map saved that way starts over.
    static let currentVersion = 2
    /// Planes kept; the one unused longest gives way.
    static let planeLimit = 8
    /// What a plane must have learned before a swipe reads it: about 25 swipes.
    static let activeWeight = 60.0
    /// A key's swipes count as at most this many.
    static let keyWeightLimit = 300.0
    /// How many swipes' worth the key as it was counts for: its position, and its size,
    /// which needs many more swipes to tell.
    static let meanStrength = 10.0
    static let spreadStrength = 40.0
    /// How far a key may move from where it was, in pitches, and how much its size may change.
    static let maxShiftX = 0.30
    static let maxShiftY = 0.35
    static let spreadRange = 0.7...1.4
    static let maxRho = 0.6
    static let monitorWindow = 48
    static let monitorMinimum = 24
    static let disengageGain: Float = -0.05
    static let engageGain: Float = 0.02
    /// A key no table describes: read with it, a swipe's ends cost what they do without a map.
    /// Swipes then size it as they land, within `spreadRange`.
    static let neutral = SwipeDecoder.KeyGaussian(muX: 0, muY: 0, sigmaX: 0.285, sigmaY: 0.285, rho: 0)

    var version = SwipeMapModel.currentVersion
    /// `AdaptiveTouchSettings.resetAt` when this was last cleared: a later reset clears it again.
    var generation: TimeInterval = 0
    var planes: [Plane] = []

    /// The map a swipe on `plane` reads: nil until it has learned enough there, and while
    /// its swipes there read better without it.
    func profile(for plane: UInt64) -> SwipeMapProfile? {
        guard let found = planes.first(where: { $0.key == plane }), found.engaged,
              found.weight >= Self.activeWeight else { return nil }
        var keys: [Character: SwipeMapKeyStats] = [:]
        for (letter, stats) in found.keys where stats.n > 0 {
            if let character = letter.first, letter.count == 1 { keys[character] = stats }
        }
        return SwipeMapProfile(keys: keys)
    }

    /// One swipe's touches on `plane`, each on the key it was meant for. `priors`: those
    /// keys as they are without the map. Returns how much better the map explained the
    /// swipe than the keys without it, before learning it.
    @discardableResult
    mutating func learn(
        _ observations: [SwipeMapObservation], plane key: UInt64,
        priors: [Character: SwipeDecoder.KeyGaussian], now: TimeInterval
    ) -> Float? {
        guard !observations.isEmpty else { return nil }
        let index: Int
        if let found = planes.firstIndex(where: { $0.key == key }) {
            index = found
        } else {
            if planes.count >= Self.planeLimit, let oldest = planes.indices.min(by: { planes[$0].lastUsed < planes[$1].lastUsed }) {
                planes.remove(at: oldest)
            }
            planes.append(Plane(key: key))
            index = planes.count - 1
        }
        var plane = planes[index]
        var gain = 0.0, weight = 0.0
        for o in observations {
            let prior = priors[o.key] ?? Self.neutral
            let learned = Self.gaussian(prior: prior, stats: plane.keys[String(o.key)])
            gain += o.weight * (Self.logLikelihood(o, learned) - Self.logLikelihood(o, prior))
            weight += o.weight
        }
        let mean = weight > 0 ? Float(gain / weight) : 0
        plane.gains.append(mean)
        if plane.gains.count > Self.monitorWindow { plane.gains.removeFirst(plane.gains.count - Self.monitorWindow) }
        if plane.gains.count >= Self.monitorMinimum {
            let average = plane.gains.reduce(0, +) / Float(plane.gains.count)
            if plane.engaged, average < Self.disengageGain { plane.engaged = false }
            if !plane.engaged, average > Self.engageGain { plane.engaged = true }
        }
        for o in observations {
            plane.keys[String(o.key), default: SwipeMapKeyStats()].add(o)
        }
        plane.swipes += 1
        plane.lastUsed = now
        planes[index] = plane
        return mean
    }

    /// Takes back a swipe `learn` just learned on `plane`: its word turned out not to be
    /// the one meant.
    mutating func unlearn(_ observations: [SwipeMapObservation], plane key: UInt64) {
        guard let index = planes.firstIndex(where: { $0.key == key }) else { return }
        for o in observations {
            var back = o
            back.weight = -o.weight
            planes[index].keys[String(o.key)]?.add(back)
        }
        planes[index].swipes = max(0, planes[index].swipes - 1)
        if !planes[index].gains.isEmpty { planes[index].gains.removeLast() }
    }

    /// A key as swipes read it: `prior` moved toward where the path was when it was meant,
    /// and sized by how widely. A few swipes barely move it; many decide it. Its size takes
    /// far more swipes than its position, and neither goes past its bound.
    static func gaussian(prior: SwipeDecoder.KeyGaussian, stats: SwipeMapKeyStats?) -> SwipeDecoder.KeyGaussian {
        guard let stats, stats.n > 0 else { return prior }
        let n = stats.n
        let meanX = stats.x / n, meanY = stats.y / n
        let k = meanStrength
        var out = prior
        out.muX = prior.muX + max(-maxShiftX, min(maxShiftX, (k * prior.muX + n * meanX) / (k + n) - prior.muX))
        out.muY = prior.muY + max(-maxShiftY, min(maxShiftY, (k * prior.muY + n * meanY) / (k + n) - prior.muY))
        // The scatter about the swipes' own mean.
        let sxx = max(0, stats.xx - n * meanX * meanX)
        let syy = max(0, stats.yy - n * meanY * meanY)
        let sxy = stats.xy - n * meanX * meanY
        let v = spreadStrength
        let varX = (v * prior.sigmaX * prior.sigmaX + sxx) / (v + n)
        let varY = (v * prior.sigmaY * prior.sigmaY + syy) / (v + n)
        let cov = (v * prior.rho * prior.sigmaX * prior.sigmaY + sxy) / (v + n)
        out.sigmaX = max(prior.sigmaX * spreadRange.lowerBound, min(prior.sigmaX * spreadRange.upperBound, varX.squareRoot()))
        out.sigmaY = max(prior.sigmaY * spreadRange.lowerBound, min(prior.sigmaY * spreadRange.upperBound, varY.squareRoot()))
        let spread = (varX * varY).squareRoot()
        out.rho = spread > 0 ? max(-maxRho, min(maxRho, cov / spread)) : prior.rho
        return out
    }

    /// How well `key` explains one touch, in nats: its own position and spread, as the map
    /// learns them. A touch far off any key counts as no farther than 12.
    static func logLikelihood(_ o: SwipeMapObservation, _ key: SwipeDecoder.KeyGaussian) -> Double {
        let m = min(12.0, key.mahalanobisSq(dx: o.dx - key.muX, dy: o.dy - key.muY))
        return -0.5 * m - key.halfLogDet()
    }
}

/// The swipe map's keeper: one for each place touches are learned in (a Duo's two screens,
/// or an iPhone's one), each with its own file beside Adaptive touch's. On while Learn how
/// I type is, cleared by Reset touch learning and by Delete what Hex learned
/// (`AdaptiveTouchSettings.requestReset`).
@MainActor
final class SwipeMap {
    enum Storage: Equatable {
        case file(URL)
        case memory
    }

    nonisolated static let fileName = "swipe-map-v1.json"
    /// Swipes learned between saves; the keyboard also saves when it closes.
    static let saveEvery = 6

    nonisolated static func fileName(for place: TouchLearningPlace?) -> String {
        place.map { "swipe-map-v1-\($0.rawValue).json" } ?? fileName
    }

    /// Where `place`'s map is kept, beside Adaptive touch's file.
    nonisolated static func defaultURL(for place: TouchLearningPlace?) -> URL? {
        AdaptiveTouch.defaultURL.map { $0.deletingLastPathComponent().appendingPathComponent(fileName(for: place)) }
    }

    /// Every place's file, for Reset touch learning.
    nonisolated static var allURLs: [URL] {
        let places: [TouchLearningPlace?] = [nil] + TouchLearningPlace.allCases
        return places.compactMap(defaultURL(for:))
    }

    private static var shared: SwipeMap?
    /// Without Full Access, the maps of the places this keyboard isn't in now: in memory
    /// only, each kept until the keyboard closes.
    private static var parked: [TouchLearningPlace?: SwipeMap] = [:]

    static var current: SwipeMap? { shared }

    /// The map for `place` while `enabled` (Learn how I type is on); nil, saving what it
    /// had, while it is off. `persistent`: the keyboard has Full Access, so the map can be
    /// saved; without it the map lives in memory. Going from one place to another saves
    /// the first and loads the second.
    static func shared(
        enabled: Bool, persistent: Bool, place: TouchLearningPlace?,
        settings: AdaptiveTouchSettings = AdaptiveTouchSettings()
    ) -> SwipeMap? {
        guard enabled else {
            shared?.save()
            shared = nil
            parked = [:]
            return nil
        }
        let storage: Storage = persistent ? (defaultURL(for: place).map(Storage.file) ?? .memory) : .memory
        if let shared, shared.storage == storage, shared.place == place {
            shared.reloadIfImported()
            return shared
        }
        if let shared {
            shared.save()
            if shared.storage == .memory { parked[shared.place] = shared }
        }
        let map: SwipeMap
        if storage == .memory, let kept = parked.removeValue(forKey: place) {
            map = kept
        } else {
            // The place being left may still be writing its file.
            writer.sync {}
            map = SwipeMap(storage: storage, place: place, settings: settings)
        }
        shared = map
        return map
    }

    let storage: Storage
    let place: TouchLearningPlace?
    private let settings: AdaptiveTouchSettings
    private(set) var model = SwipeMapModel()
    /// Bumped whenever what a swipe reads may have changed.
    private(set) var revision = 0
    private var unsaved = 0
    /// The import this map was loaded after (`ImportStamp`).
    private var importStamp: TimeInterval
    private var cache: (layout: Int, revision: Int, plane: UInt64?, profile: SwipeMapProfile?)?
    private static let writer = DispatchQueue(label: "anomaly.hex.swipe-map.writer", qos: .utility)

    init(storage: Storage, place: TouchLearningPlace? = nil, settings: AdaptiveTouchSettings = AdaptiveTouchSettings()) {
        self.storage = storage
        self.place = place
        self.settings = settings
        importStamp = settings.swipeImportStamp
        model = Self.load(storage, resetAt: settings.resetAt)
    }

    private static func load(_ storage: Storage, resetAt: TimeInterval) -> SwipeMapModel {
        if case .file(let url) = storage, let data = try? Data(contentsOf: url),
           let loaded = try? JSONDecoder().decode(SwipeMapModel.self, from: data),
           loaded.version == SwipeMapModel.currentVersion, loaded.generation >= resetAt {
            return loaded
        }
        var model = SwipeMapModel()
        model.generation = resetAt
        return model
    }

    /// An import replaced the file since this map was loaded: takes the one on disk, so the
    /// next save doesn't write the old one over it.
    private func reloadIfImported() {
        let stamp = settings.swipeImportStamp
        guard stamp != importStamp else { return }
        importStamp = stamp
        guard case .file = storage else { return }
        model = Self.load(storage, resetAt: settings.resetAt)
        unsaved = 0
        revision &+= 1
    }

    /// Reset touch learning ran since this map was loaded: it starts over.
    func applyResetIfNeeded() {
        reloadIfImported()
        let resetAt = settings.resetAt
        guard resetAt > model.generation else { return }
        model = SwipeMapModel()
        model.generation = resetAt
        unsaved = 0
        revision &+= 1
        if case .file(let url) = storage {
            Self.writer.async { try? FileManager.default.removeItem(at: url) }
        }
    }

    /// The plane `layout`'s swipes are learned on and the map they read there, if any yet.
    /// `layoutRevision` (`FullKeyboardEngine.layoutRevision`) says when the layout changed.
    func reading(_ layout: KeyboardLayout, layoutRevision: Int) -> (plane: UInt64?, profile: SwipeMapProfile?) {
        if let cache, cache.layout == layoutRevision, cache.revision == revision { return (cache.plane, cache.profile) }
        let plane = Self.plane(of: layout)
        let profile = plane.flatMap(model.profile(for:))
        cache = (layoutRevision, revision, plane, profile)
        return (plane, profile)
    }

    /// Whether swipes on `layout` read the map now.
    func isActive(_ layout: KeyboardLayout) -> Bool {
        Self.plane(of: layout).flatMap(model.profile(for:)) != nil
    }

    /// Learns one swipe's touches (`SwipeMapModel.learn`).
    @discardableResult
    func learn(
        _ observations: [SwipeMapObservation], plane: UInt64, priors: [Character: SwipeDecoder.KeyGaussian],
        now: TimeInterval = Date().timeIntervalSince1970
    ) -> Float? {
        applyResetIfNeeded()
        guard let gain = model.learn(observations, plane: plane, priors: priors, now: now) else { return nil }
        revision &+= 1
        unsaved += 1
        if unsaved >= Self.saveEvery { save() }
        return gain
    }

    /// Takes back the swipe learned last (`SwipeMapModel.unlearn`).
    func unlearn(_ observations: [SwipeMapObservation], plane: UInt64) {
        model.unlearn(observations, plane: plane)
        revision &+= 1
        unsaved += 1
    }

    /// Writes what was learned since the last save, off the main thread.
    func save() {
        reloadIfImported()
        guard unsaved > 0, case .file(let url) = storage else { return }
        unsaved = 0
        let model = model
        Self.writer.async {
            guard let data = try? JSONEncoder().encode(model) else { return }
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    /// Waits for a save under way; for tests.
    static func waitForWrites() {
        writer.sync {}
    }

    /// A key plane's name: the screen, which way up, split or not, where the Hex key is, the
    /// keyboard's width and row height, and each letter with its row. Nil off the letters page.
    nonisolated static func plane(of layout: KeyboardLayout) -> UInt64? {
        guard layout.layer == .letters else { return nil }
        let m = layout.metrics
        var signature = "\(layout.posture)|\(layout.orientation)|\(layout.isSplit)|\(layout.hexPlacement)|"
            + "\(Int((layout.width / 10).rounded()))|\(Int((m.keyHeight * 4).rounded())):\(Int(((m.keyHeight + m.rowGap) * 4).rounded()))|"
        var letters = 0
        for key in layout.keys where !key.isNumberRow {
            guard let c = key.character, c.count == 1, let letter = c.lowercased().first, letter.isLetter else { continue }
            signature.append(letter)
            signature += "\(key.row)"
            letters += 1
        }
        return letters >= 2 ? AdaptiveTouchGeometry.hash(signature) : nil
    }
}
