# SkipLiveActivities

Cross-platform Live Activities for [Skip](https://skip.dev) apps. SkipLiveActivities gives you one Swift API that starts, updates and ends a Live Activity on iOS and a Live Update on Android 16.

- **iOS**: [ActivityKit](https://developer.apple.com/documentation/activitykit) Live Activities (lock screen and Dynamic Island)
- **Android 16 (API 36)**: a promoted ongoing notification using [`Notification.ProgressStyle`](https://developer.android.com/reference/android/app/Notification.ProgressStyle)
- **Older Android**: a plain ongoing notification with a progress bar and chronometer

The lock screen and Dynamic Island UI cannot be shared between the platforms: iOS draws SwiftUI in a widget extension, and Android only allows system notification styles in a promoted Live Update. What is shared is the content and its delivery. One `LiveActivityContent`, started from the app or sent from a backend, drives both platforms.

- **Built-in template.** Title, subtitle, status chip, progress, countdown and stages, rendered on both sides with no extra code. `SkipLiveActivitiesUI` ships the iOS views for your widget extension.
- **Your own design.** Put any data you need in `values`, store images with `LiveActivityImages`, and render them with your own SwiftUI views on iOS and your own `androidPresenter` on Android. See [Your own design](#your-own-design).

## Installation

Add `skip-live-activities` to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/skiptools/skip-live-activities.git", "0.0.0"..<"2.0.0")
]
```

And add it to your Skip target:

```swift
.target(name: "MyApp", dependencies: [
    .product(name: "SkipLiveActivities", package: "skip-live-activities")
])
```

## Prerequisites

### iOS

1. Add `NSSupportsLiveActivities` to your app's `Info.plist`:

   ```xml
   <key>NSSupportsLiveActivities</key>
   <true/>
   ```

2. Add a **Widget Extension** target (Skip does not build extensions, so this is done once in Xcode) and link the `SkipLiveActivitiesUI` product to it. The whole extension is:

   ```swift
   import SwiftUI
   import WidgetKit
   import SkipLiveActivitiesUI

   @main
   struct MyWidgets: WidgetBundle {
       var body: some Widget {
           SkipLiveActivityWidget()
       }
   }
   ```

### Android

Add the permissions to your `AndroidManifest.xml`:

```xml
<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
<!-- API 36.1: lets the notification be promoted. Older systems ignore it. -->
<uses-permission android:name="android.permission.POST_PROMOTED_NOTIFICATIONS" />
```

`SkipLiveActivities.requestPermission()` asks for `POST_NOTIFICATIONS` at runtime. Promotion is a separate switch that only the user can change in system settings.

> **Android version note.** `Notification.ProgressStyle`, `setShortCriticalText` and `canPostPromotedNotifications()` are API 36. The request to be *promoted* (`setRequestPromotedOngoing` and `POST_PROMOTED_NOTIFICATIONS`) arrived in API 36.1 (Android 16 QPR2). The library sets the documented extra directly, so one build runs on every version: where promotion is unavailable you get the same notification without the promoted chip.

## Usage

```swift
import SkipLiveActivities

let manager = LiveActivityManager.shared

// permission (iOS has no prompt; Android asks for POST_NOTIFICATIONS)
let permission = await manager.requestPermission()
guard permission == .authorized || permission == .authorizedWithoutPromotion else { return }

// start: you choose the id, for example a workout id
let start = Date()
let content = LiveActivityContent(
    title: "Spinning",
    subtitle: "Studio 2",
    status: "45:00",                    // short chip text, about 7 characters
    symbol: "figure.indoor.cycle",
    timer: LiveActivityTimer(start: start, end: start.addingTimeInterval(45 * 60)),
    stages: [
        LiveActivityStage(title: "Warm-up", weight: 0.2),
        LiveActivityStage(title: "Main set", weight: 0.6),
        LiveActivityStage(title: "Cool-down", weight: 0.2)
    ],
    deepLink: URL(string: "myapp://workout/42"))
try await manager.start(id: "workout-42", content: content, staleDate: start.addingTimeInterval(60 * 60))

// update (for example app-driven progress instead of a timer)
try await manager.update(id: "workout-42", content: LiveActivityContent(title: "Spinning", progress: 0.5))

// end, keeping a final summary on screen
await manager.end(id: "workout-42",
                  finalContent: LiveActivityContent(title: "Workout done", status: "Done"),
                  dismissal: .afterSystemDefault)

// inspect and observe
let running = manager.activeIDs()
for await state in manager.observe(id: "workout-42") { /* active, stale, ended, dismissed */ }
```

### Content fields

| Field | iOS | Android 16+ | Android below 16 |
| --- | --- | --- | --- |
| `title`, `subtitle` | Lock screen text | Title and text | Title and text |
| `status` | Compact Dynamic Island trailing text | `setShortCriticalText` status chip | Not shown |
| `symbol` | SF Symbol | Drawable named like the symbol (`.` becomes `_`), else the app icon | Same |
| `timer` | `Text(timerInterval:)` and `ProgressView(timerInterval:)`, no updates needed | Chronometer (count down or up) and progress at post time | Chronometer |
| `progress` | `ProgressView(value:)` | `ProgressStyle` tracker | `setProgress` bar |
| `stages` | Stage labels | `ProgressStyle` segments | Not shown |
| `deepLink` | `widgetURL` | Tap opens the link in your app | Same |
| `values` | Read by your own views | Read by your `androidPresenter` | Same |
| `staleDate` | Marks the activity stale | `setTimeoutAfter` removes it | Same |

## Your own design

The template is a starting point. To show your own content, use the same three pieces on both platforms:

1. **Data**: `LiveActivityContent.values`, a `[String: String]` of anything your design needs. It travels with the content, also in push messages (`values.<name>` keys on Android, `values` in the iOS `content-state`).
2. **Images**: `LiveActivityImages`, a store the system UI can read. Neither a widget extension nor a notification can download images, so the app stores them first and the content refers to them by key.
3. **Rendering**: your SwiftUI views on iOS and an `androidPresenter` on Android, both reading the same content.

```swift
// the app, once at launch
LiveActivityImages.shared.appGroupIdentifier = "group.com.example.myapp"   // iOS, see below
try LiveActivityImages.shared.store(logoPNG, forKey: "team-logo")

try await LiveActivityManager.shared.start(id: "match-7", content: LiveActivityContent(
    title: "Home vs Away",
    timer: LiveActivityTimer(start: kickoff, end: kickoff.addingTimeInterval(90 * 60)),
    values: ["score": "2 - 1", "logo": "team-logo", "venue": "North Stadium"]
), staleDate: nil)
```

### iOS: your own views

Declare your own `ActivityConfiguration` in the widget extension instead of `SkipLiveActivityWidget`. Everything in the content is available on `context.state`, and `context.attributes.id` is the id you started the activity with. The template parts (`LiveActivityLockScreenView`, `LiveActivityProgressView`, `LiveActivityTemplate.dynamicIsland(_:)`) are public, so you can mix them with your own.

```swift
import ActivityKit
import SwiftUI
import WidgetKit
import SkipLiveActivities
import SkipLiveActivitiesUI

struct MatchActivity: Widget {
    init() {
        LiveActivityImages.shared.appGroupIdentifier = "group.com.example.myapp"
    }

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LiveActivityAttributes.self) { context in
            HStack {
                LiveActivityImages.shared.image(forKey: context.state.values["logo"] ?? "")?
                    .resizable().frame(width: 32, height: 32)
                VStack(alignment: .leading) {
                    Text(context.state.title).font(.headline)
                    Text(context.state.values["venue"] ?? "").font(.caption)
                }
                Spacer()
                Text(context.state.values["score"] ?? "").font(.title.bold())
            }
            .padding()
            .widgetURL(context.state.deepLink)
        } dynamicIsland: { context in
            LiveActivityTemplate.dynamicIsland(context)
        }
    }
}
```

Images on iOS live in an [App Group](https://developer.apple.com/documentation/xcode/configuring-app-groups) container, so add the same App Group to the app and the extension and set `appGroupIdentifier` in both. Keep images small: a Live Activity only shows images up to its display size.

### Android: your own presenter

Android does not allow custom views in a promoted Live Update, so instead of a view you return a `LiveActivityAndroidPresentation`: every part of a notification that Android allows there. Set the presenter once at launch, before any activity starts or a push message arrives; the library calls it each time it posts the notification.

```swift
LiveActivityManager.shared.androidPresenter = { content in
    LiveActivityAndroidPresentation(
        title: content.title,
        text: content.values["venue"],
        shortCriticalText: content.values["score"],   // the status chip
        largeImage: content.values["logo"],          // a LiveActivityImages key
        timer: content.timer,
        progress: content.effectiveProgress(),
        segments: [LiveActivityProgressSegment(weight: 1, color: "#2E7D32"),
                   LiveActivityProgressSegment(weight: 1, color: "#1565C0")],
        points: [LiveActivityProgressPoint(position: 0.5, color: "#FFFFFF")])
}
```

| Field | Notification API | Android |
| --- | --- | --- |
| `title`, `text`, `subText` | `setContentTitle`, `setContentText`, `setSubText` | All |
| `bigText` | `BigTextStyle` (when there is no progress) | All |
| `shortCriticalText` | Status chip, `setShortCriticalText` | 16+ |
| `smallIcon` | Drawable resource name, else the app icon | All |
| `largeImage` | `setLargeIcon`, from `LiveActivityImages` | All |
| `timer` | Chronometer, counting down or up | All |
| `progress` | `ProgressStyle` progress, else `setProgress` | All |
| `segments`, `points` | `ProgressStyle` segments and points, with colours | 16+ |
| `trackerImage` | `ProgressStyle` tracker icon, from `LiveActivityImages` | 16+ |
| `deepLink` | Tap target | All |

With progress or segments the notification uses `ProgressStyle`, else with `bigText` the `BigTextStyle`, else the standard style. All three can be promoted. `LiveActivityAndroidPresentation.template(for:at:)` is the built-in mapping, a good starting point for your own.

### Permissions

`permissionStatus()` returns `.authorized`, `.authorizedWithoutPromotion` (Android: notifications work, but promotion is off or the OS is older than 36.1, so the plain notification is shown), `.notDetermined` (Android: not asked yet) or `.denied`. Callers never branch on the Android API level.

## What cannot be shared

- **The iOS UI** is SwiftUI inside a WidgetKit extension, which the app owner adds once (see Prerequisites).
- **Custom Android layouts.** Promoted notifications cannot use custom views. The `androidPresenter` gives you every option Android does allow, so the look differs per platform but the content does not.
- **Typed attributes.** v1 uses one fixed `LiveActivityAttributes` type. Apps that need their own can use the iOS escape hatch below.
- **Starting from the background on iOS** needs a push-to-start from your backend (iOS 17.2+); see [Starting from a push](#starting-from-a-push). Android starts from a push data message the same way.
- **Lifetime.** iOS ends an activity after about 8 hours, with up to 4 more on the lock screen. Android has no such limit.

## Platform-specific access

### iOS: push tokens

```swift
#if !SKIP
LiveActivityManager.shared.requestsPushTokens = true   // before start(); needs the push entitlement
for await token in LiveActivityManager.shared.pushToken(for: "workout-42") {
    // send `token` to your backend to update the activity through APNs
}
#endif
```

`LiveActivityAttributes` (`ActivityAttributes` with `ContentState = LiveActivityContent`) is public on iOS, so you can use ActivityKit directly alongside the manager.

### Starting from a push

Both platforms can be started and updated by your backend while the app is closed. The mechanism differs, so the library gives you one hook per platform.

**iOS 17.2+: push-to-start token.** Send the token to your backend. With it the backend starts an activity through APNs (`event: "start"`, `attributes-type: "LiveActivityAttributes"`, `attributes: {"id": ...}`, and the encoded `LiveActivityContent` as `content-state`).

```swift
#if !SKIP
if #available(iOS 17.2, *) {
    // keep this running from launch: the system can issue a new token at any time
    for await token in LiveActivityManager.shared.pushToStartTokens() {
        // send `token` to your backend
    }
}
#endif
```

`pushToStartToken` returns the current token, or `nil` until the system issued one.

An activity started this way is a new activity to the app, and the backend needs its own token to update or end it. Pick it up with `activityStarts()`, which reports every activity that appears, including remotely started ones:

```swift
#if !SKIP
if #available(iOS 17.2, *) {
    for await id in LiveActivityManager.shared.activityStarts() {
        Task {
            for await token in LiveActivityManager.shared.pushToken(for: id) {
                // send `token` for activity `id` to your backend
            }
        }
    }
}
#endif
```

**Android: FCM data message.** A data message starts the app process even when it is closed. Hand its data to the library from your `FirebaseMessagingService.onMessageReceived` (or from Swift, where you receive the data):

```swift
if await LiveActivityManager.shared.handleRemoteMessage(message.data) { return }
```

It returns `true` for Live Activity messages (the others are left to you). The data values are strings:

| Key | Meaning |
| --- | --- |
| `type` | `live_activity` (required) |
| `action` | `show` starts the activity or updates it when running (default), `end` removes it |
| `id` | Activity id (required, the same ids as `start(id:...)`) |
| `title` | Main line (required for `show`) |
| `subtitle`, `status`, `symbol` | Optional, empty means none |
| `timerStart`, `timerEnd` | Epoch milliseconds |
| `countsDown` | `false` counts up, anything else counts down |
| `progress` | 0 to 1, ignored when a timer is set |
| `deepLink` | Opened when the user taps the activity |
| `staleDate` | Epoch milliseconds when the notification removes itself |
| `values.<name>` | Becomes `values["<name>"]` of the content, for your presenter |

Send the message with high priority so it is delivered while the device is idle. The notification permission must already be granted: the library never prompts from a background message.

### Android

The notification uses the channel `skip.liveactivities` and the activity id as notification tag, so you can inspect it with `NotificationManager.getActiveNotifications()`.

## Building

This project is a Swift Package Manager module that uses the [Skip](https://skip.dev) plugin to build the package for both iOS and Android.

## Testing

The module can be tested using the standard `swift test` command or by running the test target for the macOS destination in Xcode, which will run the Swift tests as well as the transpiled Kotlin JUnit tests in the Robolectric Android simulation environment.

Parity testing can be performed with `skip test`, which will output a table of the test results for both platforms.

The iOS-only code (ActivityKit and the widget views) is not compiled by `swift test` on macOS. Build it with:

```bash
xcodebuild build -scheme SkipLiveActivitiesUI -destination 'generic/platform=iOS Simulator' -skipPackagePluginValidation
```

## License

Apache License 2.0. See [LICENSE.txt](LICENSE.txt).
