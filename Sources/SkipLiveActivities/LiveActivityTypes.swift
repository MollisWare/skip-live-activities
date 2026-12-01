#if !SKIP_BRIDGE
import Foundation

/// A countdown or count-up that the operating system renders without further updates.
public struct LiveActivityTimer: Hashable, Sendable {
    /// When the timer started. Used to compute elapsed progress.
    public var start: Date
    /// When the timer ends.
    public var end: Date
    /// `true` to show the remaining time, `false` to show the elapsed time.
    public var countsDown: Bool

    public init(start: Date, end: Date, countsDown: Bool = true) {
        self.start = start
        self.end = end
        self.countsDown = countsDown
    }

    /// Fraction of the interval that has elapsed at `date`, clamped to 0...1.
    public func progress(at date: Date = Date()) -> Double {
        let total = end.timeIntervalSince1970 - start.timeIntervalSince1970
        if total <= 0.0 { return 1.0 }
        let elapsed = date.timeIntervalSince1970 - start.timeIntervalSince1970
        return min(1.0, max(0.0, elapsed / total))
    }
}

/// One step of a multi-step activity, such as warm-up, main set and cool-down.
public struct LiveActivityStage: Hashable, Sendable {
    /// Short name of the step.
    public var title: String
    /// Relative length of the step. Stages are drawn proportionally to their weights.
    public var weight: Double

    public init(title: String, weight: Double = 1.0) {
        self.title = title
        self.weight = weight
    }
}

/// The platform-neutral description of what a Live Activity shows.
///
/// The same content renders as an ActivityKit Live Activity on iOS and as a
/// promoted ongoing notification on Android 16.
///
/// The named fields drive the built-in template on both platforms. Apps that bring their own
/// presentation put whatever else they need in `values` and read it back in their own iOS widget
/// views and Android presenter (see `LiveActivityManager.androidPresenter`), so one content value,
/// started locally or sent from a backend, drives both platforms.
public struct LiveActivityContent: Hashable, Sendable {
    /// Main line.
    public var title: String
    /// Secondary line.
    public var subtitle: String?
    /// Short chip text, about 7 characters (Dynamic Island, Android status chip).
    public var status: String?
    /// SF Symbol name. On Android it is mapped to a drawable by name, falling back to the app icon.
    public var symbol: String?
    /// App-driven progress from 0 to 1. Ignored when `timer` is set.
    public var progress: Double?
    /// Time-based progress the OS keeps running on its own.
    public var timer: LiveActivityTimer?
    /// Optional steps shown as progress segments.
    public var stages: [LiveActivityStage]
    /// Opened when the user taps the activity.
    public var deepLink: URL?
    /// App-defined values for custom presentations. The built-in template ignores them.
    ///
    /// Keep it small: on iOS the whole content, including these values, must stay under ActivityKit's
    /// 4 KB limit. Images do not go here; store them with `LiveActivityImages` and put the key here.
    public var values: [String: String]

    public init(
        title: String,
        subtitle: String? = nil,
        status: String? = nil,
        symbol: String? = nil,
        progress: Double? = nil,
        timer: LiveActivityTimer? = nil,
        stages: [LiveActivityStage] = [],
        deepLink: URL? = nil,
        values: [String: String] = [:]
    ) {
        self.title = title
        self.subtitle = subtitle
        self.status = status
        self.symbol = symbol
        self.progress = progress
        self.timer = timer
        self.stages = stages
        self.deepLink = deepLink
        self.values = values
    }

    /// The progress to display at `date`: timer progress if there is a timer, otherwise the app-driven value.
    public func effectiveProgress(at date: Date = Date()) -> Double? {
        if let timer = timer { return timer.progress(at: date) }
        if let progress = progress { return min(1.0, max(0.0, progress)) }
        return nil
    }
}

#if !SKIP
// Codable is declared here, outside the transpiled and bridged declarations: in bridging mode Skip
// generates a native Swift type for each public struct that cannot synthesize Codable (it wraps a
// JNI peer). ActivityKit needs it on iOS, where the compiler synthesizes it from these extensions.
extension LiveActivityTimer: Codable {}
extension LiveActivityStage: Codable {}

// Written by hand so that content encoded before `values` existed (for example a backend's push
// payload) still decodes: a synthesized decoder would require the key.
extension LiveActivityContent: Codable {
    enum CodingKeys: String, CodingKey {
        case title, subtitle, status, symbol, progress, timer, stages, deepLink, values
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            title: try container.decode(String.self, forKey: .title),
            subtitle: try container.decodeIfPresent(String.self, forKey: .subtitle),
            status: try container.decodeIfPresent(String.self, forKey: .status),
            symbol: try container.decodeIfPresent(String.self, forKey: .symbol),
            progress: try container.decodeIfPresent(Double.self, forKey: .progress),
            timer: try container.decodeIfPresent(LiveActivityTimer.self, forKey: .timer),
            stages: try container.decodeIfPresent([LiveActivityStage].self, forKey: .stages) ?? [],
            deepLink: try container.decodeIfPresent(URL.self, forKey: .deepLink),
            values: try container.decodeIfPresent([String: String].self, forKey: .values) ?? [:])
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(title, forKey: .title)
        try container.encodeIfPresent(subtitle, forKey: .subtitle)
        try container.encodeIfPresent(status, forKey: .status)
        try container.encodeIfPresent(symbol, forKey: .symbol)
        try container.encodeIfPresent(progress, forKey: .progress)
        try container.encodeIfPresent(timer, forKey: .timer)
        try container.encode(stages, forKey: .stages)
        try container.encodeIfPresent(deepLink, forKey: .deepLink)
        if !values.isEmpty { try container.encode(values, forKey: .values) }
    }
}
#endif

/// Whether the app may show Live Activities.
public enum LiveActivityPermission: String, Codable, Sendable {
    /// The user has not been asked yet (Android only; iOS has no prompt).
    case notDetermined
    /// The user turned Live Activities or notifications off.
    case denied
    /// Fully enabled.
    case authorized
    /// Android only: notifications work, but the user (or an OS older than Android 16) does not allow
    /// promoted Live Updates, so a plain ongoing notification is shown instead.
    case authorizedWithoutPromotion
}

/// How an ended activity leaves the screen.
public enum LiveActivityDismissal: Sendable {
    /// Remove right away.
    case immediate
    /// Keep the final content visible until the OS removes it (iOS: up to four hours; Android: until dismissed).
    case afterSystemDefault
    /// Keep the final content visible until the given date.
    case after(Date)
}

/// Lifecycle state reported by `LiveActivityManager.observe(id:)`.
public enum LiveActivityState: String, Codable, Sendable {
    case active
    case stale
    case ended
    /// The user swiped the activity away.
    case dismissed
}

public enum LiveActivityError: Error, Sendable {
    /// The platform or device does not support Live Activities.
    case unsupported
    /// Permission has not been granted.
    case notPermitted
    /// An activity with this id is already running.
    case alreadyExists(String)
    /// There is no running activity with this id.
    case notFound(String)
    /// The platform rejected the request.
    case failed(String)
}
#endif
