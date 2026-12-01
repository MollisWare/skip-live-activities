import Testing
import OSLog
import Foundation
@testable import SkipLiveActivities

let logger: Logger = Logger(subsystem: "SkipLiveActivities", category: "Tests")

@Suite struct SkipLiveActivitiesTests {

    @Test func testContentDefaults() throws {
        let content = LiveActivityContent(title: "Workout")
        #expect(content.title == "Workout")
        #expect(content.subtitle == nil)
        #expect(content.status == nil)
        #expect(content.symbol == nil)
        #expect(content.progress == nil)
        #expect(content.timer == nil)
        #expect(content.stages.isEmpty)
        #expect(content.deepLink == nil)
        #expect(content.values.isEmpty)
    }

    #if !SKIP // Codable is iOS/macOS only, see LiveActivityTypes.swift
    @Test func testContentCodableRoundTrip() throws {
        let start = Date(timeIntervalSince1970: 1_000_000)
        let content = LiveActivityContent(
            title: "Spinning",
            subtitle: "Room 2",
            status: "12:00",
            symbol: "figure.indoor.cycle",
            progress: 0.25,
            timer: LiveActivityTimer(start: start, end: start.addingTimeInterval(3600), countsDown: true),
            stages: [LiveActivityStage(title: "Warm-up", weight: 0.2), LiveActivityStage(title: "Main set", weight: 0.8)],
            deepLink: URL(string: "club://workout/42"))
        let data = try JSONEncoder().encode(content)
        let decoded = try JSONDecoder().decode(LiveActivityContent.self, from: data)
        #expect(decoded.title == "Spinning")
        #expect(decoded.subtitle == "Room 2")
        #expect(decoded.status == "12:00")
        #expect(decoded.symbol == "figure.indoor.cycle")
        #expect(decoded.progress == 0.25)
        #expect(decoded.timer?.countsDown == true)
        #expect(decoded.stages.count == 2)
        #expect(decoded.stages[1].title == "Main set")
        #expect(decoded.deepLink?.absoluteString == "club://workout/42")
        #expect(decoded.values.isEmpty)
    }

    @Test func testContentValuesRoundTrip() throws {
        let content = LiveActivityContent(title: "Row", values: ["coach": "Anna", "logo": "club-logo"])
        let decoded = try JSONDecoder().decode(LiveActivityContent.self, from: try JSONEncoder().encode(content))
        #expect(decoded.values == ["coach": "Anna", "logo": "club-logo"])
    }

    @Test func testContentWithoutValuesKeyDecodes() throws {
        // payloads encoded before `values` existed, for example a backend's push content-state
        let json = #"{"title":"Spinning","stages":[]}"#
        let decoded = try JSONDecoder().decode(LiveActivityContent.self, from: Data(json.utf8))
        #expect(decoded.title == "Spinning")
        #expect(decoded.values.isEmpty)
        let minimal = try JSONDecoder().decode(LiveActivityContent.self, from: Data(#"{"title":"T"}"#.utf8))
        #expect(minimal.stages.isEmpty)
    }
    #endif

    @Test func testTimerProgress() throws {
        let start = Date(timeIntervalSince1970: 1000)
        let timer = LiveActivityTimer(start: start, end: start.addingTimeInterval(100))
        #expect(timer.countsDown == true)
        #expect(timer.progress(at: start.addingTimeInterval(-10)) == 0.0)
        #expect(timer.progress(at: start.addingTimeInterval(25)) == 0.25)
        #expect(timer.progress(at: start.addingTimeInterval(500)) == 1.0)
        let empty = LiveActivityTimer(start: start, end: start)
        #expect(empty.progress(at: start) == 1.0)
    }

    @Test func testEffectiveProgressPrefersTimer() throws {
        let start = Date(timeIntervalSince1970: 1000)
        let timer = LiveActivityTimer(start: start, end: start.addingTimeInterval(100))
        let both = LiveActivityContent(title: "A", progress: 0.9, timer: timer)
        #expect(both.effectiveProgress(at: start.addingTimeInterval(50)) == 0.5)
        let manual = LiveActivityContent(title: "B", progress: 1.5)
        #expect(manual.effectiveProgress() == 1.0)
        let none = LiveActivityContent(title: "C")
        #expect(none.effectiveProgress() == nil)
    }

    @Test func testActiveIDsStartsEmpty() throws {
        #expect(LiveActivityManager.shared.activeIDs().isEmpty)
    }

    @Test func testUpdateUnknownActivityThrows() async throws {
        var threw = false
        do {
            try await LiveActivityManager.shared.update(id: "does-not-exist", content: LiveActivityContent(title: "X"))
        } catch {
            // not found, not permitted or unsupported, depending on the platform
            threw = true
        }
        #expect(threw)
    }

    @Test func testEndUnknownActivityIsNoOp() async throws {
        await LiveActivityManager.shared.end(id: "does-not-exist", finalContent: nil, dismissal: LiveActivityDismissal.immediate)
        #expect(LiveActivityManager.shared.activeIDs().isEmpty)
    }

    // MARK: - Remote messages

    @Test func testRemoteShowMessageParses() throws {
        let command = LiveActivityRemoteCommand.parse([
            "type": "live_activity",
            "action": "show",
            "id": "workout-1",
            "title": "Spinning",
            "subtitle": "Studio 2",
            "timerStart": "1000000",
            "timerEnd": "4600000",
            "countsDown": "false",
            "deepLink": "club://workout/1"
        ])
        #expect(command != nil)
        #expect(command?.id == "workout-1")
        #expect(command?.isEnd == false)
        #expect(command?.content?.title == "Spinning")
        #expect(command?.content?.subtitle == "Studio 2")
        #expect(command?.content?.timer?.countsDown == false)
        #expect(command?.content?.timer?.start == Date(timeIntervalSince1970: 1000.0))
        #expect(command?.content?.timer?.end == Date(timeIntervalSince1970: 4600.0))
        #expect(command?.content?.deepLink?.absoluteString == "club://workout/1")
        #expect(command?.staleDate == nil)
    }

    @Test func testRemoteMessageCarriesValues() throws {
        let command = LiveActivityRemoteCommand.parse([
            "type": "live_activity", "id": "a", "title": "T",
            "values.coach": "Anna", "values.logo": "club-logo", "values.": "ignored", "coach": "not a value"
        ])
        #expect(command?.content?.values == ["coach": "Anna", "logo": "club-logo"])
    }

    @Test func testRemoteEmptyValuesBecomeNil() throws {
        let command = LiveActivityRemoteCommand.parse([
            "type": "live_activity", "action": "show", "id": "a", "title": "T",
            "subtitle": "", "deepLink": "", "status": ""
        ])
        #expect(command?.content?.subtitle == nil)
        #expect(command?.content?.status == nil)
        #expect(command?.content?.deepLink == nil)
        #expect(command?.content?.timer == nil)
    }

    @Test func testRemoteEndMessageParses() throws {
        let command = LiveActivityRemoteCommand.parse(["type": "live_activity", "action": "end", "id": "workout-1"])
        #expect(command?.isEnd == true)
        #expect(command?.id == "workout-1")
        #expect(command?.content == nil)
    }

    @Test func testRemoteIgnoresOtherMessages() throws {
        #expect(LiveActivityRemoteCommand.parse([:]) == nil)
        #expect(LiveActivityRemoteCommand.parse(["type": "workout", "id": "1", "title": "T"]) == nil)
        #expect(LiveActivityRemoteCommand.parse(["type": "live_activity", "action": "show", "title": "T"]) == nil)
        #expect(LiveActivityRemoteCommand.parse(["type": "live_activity", "action": "show", "id": "1"]) == nil)
        #expect(LiveActivityRemoteCommand.parse(["type": "live_activity", "action": "bogus", "id": "1", "title": "T"]) == nil)
    }

    @Test func testHandleRemoteMessageConsumesOnlyOwnMessages() async throws {
        let other = await LiveActivityManager.shared.handleRemoteMessage(["type": "workout"])
        #expect(other == false)
        // ending an activity that is not running is a no-op but the message is still ours
        let ours = await LiveActivityManager.shared.handleRemoteMessage(["type": "live_activity", "action": "end", "id": "does-not-exist"])
        #expect(ours == true)
    }

    // MARK: - Android presentation

    @Test func testTemplatePresentationMapsContent() throws {
        let start = Date(timeIntervalSince1970: 1000)
        let content = LiveActivityContent(
            title: "Spinning", subtitle: "Studio 2", status: "12:00", symbol: "figure.indoor.cycle",
            timer: LiveActivityTimer(start: start, end: start.addingTimeInterval(100)),
            stages: [LiveActivityStage(title: "Warm-up", weight: 0.25), LiveActivityStage(title: "Main", weight: 0.75)],
            deepLink: URL(string: "club://workout/1"))
        let presentation = LiveActivityAndroidPresentation.template(for: content, at: start.addingTimeInterval(50))
        #expect(presentation.title == "Spinning")
        #expect(presentation.text == "Studio 2")
        #expect(presentation.shortCriticalText == "12:00")
        #expect(presentation.smallIcon == "figure.indoor.cycle")
        #expect(presentation.progress == 0.5)
        #expect(presentation.segments.count == 2)
        #expect(presentation.segments[1].weight == 0.75)
        #expect(presentation.timer?.countsDown == true)
        #expect(presentation.deepLink?.absoluteString == "club://workout/1")
        #expect(presentation.showsProgress)
        #expect(!LiveActivityAndroidPresentation.template(for: LiveActivityContent(title: "Plain")).showsProgress)
    }

    @Test func testPresenterOverridesTemplate() throws {
        let manager = LiveActivityManager.shared
        let content = LiveActivityContent(title: "Row", values: ["coach": "Anna"])
        #expect(manager.presentation(for: content).text == nil)
        manager.androidPresenter = { content in
            LiveActivityAndroidPresentation(title: content.title, text: content.values["coach"], bigText: "Long text")
        }
        let custom = manager.presentation(for: content)
        manager.androidPresenter = nil
        #expect(custom.title == "Row")
        #expect(custom.text == "Anna")
        #expect(custom.bigText == "Long text")
        #expect(!custom.showsProgress)
    }

    @Test func testColorValidation() throws {
        #expect(LiveActivityAndroidPresentation.isValidColor("#C5E03D"))
        #expect(LiveActivityAndroidPresentation.isValidColor("#80c5e03d"))
        #expect(!LiveActivityAndroidPresentation.isValidColor("C5E03D"))
        #expect(!LiveActivityAndroidPresentation.isValidColor("#C5E03"))
        #expect(!LiveActivityAndroidPresentation.isValidColor("#GGGGGG"))
        #expect(!LiveActivityAndroidPresentation.isValidColor("red"))
    }

    // MARK: - Images

    @Test func testImageKeyValidation() throws {
        #expect(LiveActivityImages.isValidKey("club-logo_2.png"))
        #expect(!LiveActivityImages.isValidKey(""))
        #expect(!LiveActivityImages.isValidKey(".hidden"))
        #expect(!LiveActivityImages.isValidKey("../escape"))
        #expect(!LiveActivityImages.isValidKey("a/b"))
        #expect(!LiveActivityImages.isValidKey("with space"))
    }

    @Test func testImageStoreRoundTrip() throws {
        let images = LiveActivityImages.shared
        let key = "test-image-\(Int(Date().timeIntervalSince1970))"
        #expect(images.fileURL(forKey: key) == nil)
        let bytes = "png".data(using: String.Encoding.utf8)!
        try images.store(bytes, forKey: key)
        let url = images.fileURL(forKey: key)
        #expect(url != nil)
        if let url = url {
            #expect(try Data(contentsOf: url) == bytes)
        }
        images.removeImage(forKey: key)
        #expect(images.fileURL(forKey: key) == nil)
    }

    @Test func testImageStoreRejectsInvalidKey() throws {
        var threw = false
        do {
            try LiveActivityImages.shared.store("x".data(using: String.Encoding.utf8)!, forKey: "../escape")
        } catch {
            threw = true
        }
        #expect(threw)
    }
}
