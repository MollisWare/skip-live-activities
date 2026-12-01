#if !SKIP_BRIDGE
import Foundation

/// Images for Live Activities, stored where the system UI can use them.
///
/// A Live Activity cannot download anything: on iOS the widget extension is a separate process
/// without network access, and on Android the notification is drawn from what the app hands it.
/// Store an image once (for example a logo you downloaded) and refer to it by key, from
/// `LiveActivityContent.values` on iOS and from `LiveActivityAndroidPresentation` on Android.
///
/// - iOS: files go to the App Group container named by `appGroupIdentifier`, which the app and the
///   widget extension must both have. The extension reads them with `fileURL(forKey:)` (or the
///   `image(forKey:)` helper in `SkipLiveActivitiesUI`). Keep images small: ActivityKit does not show
///   images larger than the activity's display size.
/// - Android: files go to the app's private files directory.
public final class LiveActivityImages {
    /// Shared instance.
    public nonisolated(unsafe) static let shared = LiveActivityImages()

    /// iOS: the App Group shared by the app and the widget extension. Set it in both before use.
    /// Ignored on Android.
    public var appGroupIdentifier: String?

    private init() {
    }

    /// Stores `data` (PNG or JPEG) under `key`, replacing an earlier image with the same key.
    /// - Parameter key: Letters, digits, `.`, `-` and `_` only.
    public func store(_ data: Data, forKey key: String) throws {
        guard let url = location(forKey: key) else {
            throw LiveActivityError.failed("No image directory: invalid key or missing App Group")
        }
        let directory = url.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        try data.write(to: url)
    }

    /// Removes the image stored under `key`, if any.
    public func removeImage(forKey key: String) {
        guard let url = location(forKey: key), FileManager.default.fileExists(atPath: url.path) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// The file of the image stored under `key`, or `nil` when there is none.
    public func fileURL(forKey key: String) -> URL? {
        guard let url = location(forKey: key), FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    /// Where the image for `key` lives, whether or not it exists. `nil` for an invalid key or no directory.
    func location(forKey key: String) -> URL? {
        guard Self.isValidKey(key), let directory = directory() else { return nil }
        return directory.appendingPathComponent(key, isDirectory: false)
    }

    static func isValidKey(_ key: String) -> Bool {
        if key.isEmpty || key.count > 100 || key.hasPrefix(".") { return false }
        let allowed = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_"
        for character in key {
            if !allowed.contains(character) { return false }
        }
        return true
    }

    private func directory() -> URL? {
        #if SKIP
        let files = ProcessInfo.processInfo.androidContext.getFilesDir().getAbsolutePath()
        return URL(fileURLWithPath: files, isDirectory: true).appendingPathComponent("SkipLiveActivities", isDirectory: true)
        #elseif os(iOS)
        guard let group = appGroupIdentifier,
              let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
        return container.appendingPathComponent("SkipLiveActivities", isDirectory: true)
        #else
        // macOS (tests): a group container when one is set, otherwise the temporary directory
        if let group = appGroupIdentifier,
           let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) {
            return container.appendingPathComponent("SkipLiveActivities", isDirectory: true)
        }
        return FileManager.default.temporaryDirectory.appendingPathComponent("SkipLiveActivities", isDirectory: true)
        #endif
    }
}
#endif
