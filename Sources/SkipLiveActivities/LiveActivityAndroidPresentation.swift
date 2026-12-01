#if !SKIP_BRIDGE
import Foundation

/// One segment of the Android progress bar (`Notification.ProgressStyle.Segment`).
public struct LiveActivityProgressSegment: Hashable, Sendable {
    /// Relative length. Segments are drawn proportionally to their weights.
    public var weight: Double
    /// `#RRGGBB` or `#AARRGGBB`. `nil` uses the system colour. Invalid values are ignored.
    public var color: String?

    public init(weight: Double = 1.0, color: String? = nil) {
        self.weight = weight
        self.color = color
    }
}

/// A marker on the Android progress bar (`Notification.ProgressStyle.Point`).
public struct LiveActivityProgressPoint: Hashable, Sendable {
    /// Where the marker sits, from 0 (start) to 1 (end).
    public var position: Double
    /// `#RRGGBB` or `#AARRGGBB`. `nil` uses the system colour. Invalid values are ignored.
    public var color: String?

    public init(position: Double, color: String? = nil) {
        self.position = position
        self.color = color
    }
}

/// How a Live Activity looks on Android: the parts of a notification that Android allows in a
/// promoted Live Update.
///
/// Android does not allow custom views in a promoted notification, so this is the full set of
/// system options instead of a view. Return one from `LiveActivityManager.androidPresenter` to build
/// it from your content (including `LiveActivityContent.values`); without a presenter the library
/// uses `template(for:at:)`.
///
/// The style follows from the fields: with `progress` or `segments` it is a `ProgressStyle`
/// (Android 16), else with `bigText` a `BigTextStyle`, else the standard style. All three can be promoted.
/// Below Android 16 the progress becomes a plain progress bar.
public struct LiveActivityAndroidPresentation: Hashable, Sendable {
    /// Content title. Required for promotion.
    public var title: String
    /// Content text, the second line.
    public var text: String?
    /// Small text in the header, next to the app name.
    public var subText: String?
    /// Expanded text (`BigTextStyle`). Ignored when the progress style is used.
    public var bigText: String?
    /// Android 16: the status chip text (`setShortCriticalText`), about 7 characters.
    public var shortCriticalText: String?
    /// Drawable resource name for the small icon. `nil` or not found uses the app icon.
    public var smallIcon: String?
    /// Key of an image in `LiveActivityImages`, shown as the large icon.
    public var largeImage: String?
    /// A chronometer the system keeps running (counting down to `end` or up from `start`).
    public var timer: LiveActivityTimer?
    /// Progress from 0 to 1.
    public var progress: Double?
    /// Android 16: progress bar segments. Without segments the bar is one segment.
    public var segments: [LiveActivityProgressSegment]
    /// Android 16: markers on the progress bar.
    public var points: [LiveActivityProgressPoint]
    /// Android 16: key of an image in `LiveActivityImages`, drawn as the progress tracker.
    public var trackerImage: String?
    /// Opened when the user taps the notification. `nil` opens the app.
    public var deepLink: URL?

    public init(
        title: String,
        text: String? = nil,
        subText: String? = nil,
        bigText: String? = nil,
        shortCriticalText: String? = nil,
        smallIcon: String? = nil,
        largeImage: String? = nil,
        timer: LiveActivityTimer? = nil,
        progress: Double? = nil,
        segments: [LiveActivityProgressSegment] = [],
        points: [LiveActivityProgressPoint] = [],
        trackerImage: String? = nil,
        deepLink: URL? = nil
    ) {
        self.title = title
        self.text = text
        self.subText = subText
        self.bigText = bigText
        self.shortCriticalText = shortCriticalText
        self.smallIcon = smallIcon
        self.largeImage = largeImage
        self.timer = timer
        self.progress = progress
        self.segments = segments
        self.points = points
        self.trackerImage = trackerImage
        self.deepLink = deepLink
    }

    /// The built-in template: title and subtitle, status chip, symbol as small icon, timer as
    /// chronometer, progress at `date` (timer progress when there is a timer) and stages as segments.
    public static func template(for content: LiveActivityContent, at date: Date = Date()) -> LiveActivityAndroidPresentation {
        var segments: [LiveActivityProgressSegment] = []
        for stage in content.stages {
            segments.append(LiveActivityProgressSegment(weight: stage.weight))
        }
        return LiveActivityAndroidPresentation(
            title: content.title,
            text: content.subtitle,
            shortCriticalText: content.status,
            smallIcon: content.symbol,
            timer: content.timer,
            progress: content.effectiveProgress(at: date),
            segments: segments,
            deepLink: content.deepLink)
    }

    /// Whether the presentation shows a progress bar.
    public var showsProgress: Bool {
        progress != nil || !segments.isEmpty
    }

    /// Whether `color` is `#RRGGBB` or `#AARRGGBB`, the formats Android's `Color.parseColor` accepts here.
    static func isValidColor(_ color: String) -> Bool {
        guard color.hasPrefix("#"), color.count == 7 || color.count == 9 else { return false }
        let hexDigits = "0123456789abcdefABCDEF"
        for character in color.dropFirst() {
            if !hexDigits.contains(character) { return false }
        }
        return true
    }
}
#endif
