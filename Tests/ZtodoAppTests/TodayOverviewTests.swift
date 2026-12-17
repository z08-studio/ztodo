import CoreLocation
import Foundation
import Testing
import ZtodoCore
@testable import Ztodo

struct TodayOverviewTests {
    @Test func timerKeepsTheActionsAndFieldAlignedBesideTheClock() {
        for width: CGFloat in [346, 405, 575, 840] {
            let layout = TimerLayout(width: width, short: false)
            #expect(layout.paired)
            #expect(layout.actionsWidth == layout.fieldWidth)
            #expect(layout.actionsWidth >= 150)
            #expect(layout.fieldWidth <= 272)
            #expect(width - layout.controlsWidth - layout.diameter >= 120)
            let chips = CGFloat(layout.recentPageSize)
            #expect(chips * 46 + (chips - 1) * layout.gap + 48 <= layout.actionsWidth)
        }
    }

    @Test func timerReflowsWhenOpeningTheInspector() {
        let narrow = TimerLayout(width: 216, short: true)
        #expect(narrow.stacked)
        #expect(narrow.fieldWidth >= 110)
        #expect(narrow.actionsWidth >= 96)
        #expect(narrow.recentPageSize == 1)
        #expect(narrow.actionsWidth + narrow.gap + narrow.fieldWidth == narrow.width)

        let inspector = TodayLayout(width: 240, height: 360)
        #expect(inspector.timer.popover && inspector.timer.mini)
        #expect(inspector.timer.width >= 80)
        #expect(inspector.timer.actionsWidth >= 200)
    }

    @Test func bothClocksAndTaskProgressFitTheBoardAtEveryBreakpoint() {
        for width: CGFloat in [240, 299, 300, 360, 440, 480, 540, 600, 720, 900, 980, 1024, 1450, 2048] {
            let layout = TodayLayout(width: width, height: 620)
            let timer = layout.timer
            let side = layout.margin + layout.inset + layout.gap + 1 + timer.width
            #expect(abs(side * 2 + layout.progressWidth - width) < 0.001)
            #expect(layout.progressWidth >= 42)
            #expect(timer.actionsWidth >= 96)
            #expect(timer.fieldWidth >= 110)
            if !timer.popover { #expect(timer.controlsWidth <= timer.width) }
            if width >= 600 { #expect(!timer.popover) }
            if width >= 1024 { #expect(!timer.stacked) }
        }
    }

    @Test func todayCountsEachPlannedEntryOnceAndKeepsHiddenCompletions() {
        let now = Date()
        let schedule = Schedule(now: now, calendar: Calendar(identifier: .gregorian))
        var planner = Planner()
        var task = Todo("Write", day: schedule.today)
        task.steps = [Step("Outline", time: now), Step("Draft", time: now)]
        var stepOnly = Todo("Review")
        stepOnly.steps = [Step("Read", time: now)]
        var weekly = Todo("Book tickets")
        weekly.setAddedToWeek(true, in: schedule)
        planner.items = [task, stepOnly, weekly, Todo("Unscheduled")]
        func progress() -> TodayProgress {
            TodayProgress(tasks: planner.entries(in: .today, schedule: schedule))
        }
        #expect(progress().total == 4)
        #expect(progress().fraction == 0)
        planner.items[0].steps[0].isDone = true
        planner.items[1].steps[0].isDone = true
        #expect(progress().summary == "2 of 4 done")
        #expect(progress().percent == 50)
        planner.items[0].steps[1].isDone = true
        planner.toggle(task.id, at: Date(), calendar: schedule.calendar)
        #expect(progress().remaining == 0)
        #expect(progress().percent == 100)
        planner.toggle(task.id, at: Date(), calendar: schedule.calendar)
        #expect(progress().remaining == 1)
    }

    @Test func emptyAndNearlyDoneAreDistinctFromComplete() {
        let empty = TodayProgress(tasks: [])
        #expect(empty.summary == "No tasks yet")
        #expect(empty.fraction == 0)
        var planner = Planner()
        let task = Todo("A")
        planner.items = [task]
        planner.toggle(task.id, at: Date(), calendar: Calendar(identifier: .gregorian))
        let almost = TodayProgress(tasks: Array(repeating: PlanEntry(planner.items[0]), count: 200) + [PlanEntry(task)])
        #expect(almost.percent == 99)
        #expect(almost.remaining == 1)
    }
}

private let weatherFixture = Data("""
{
  "timezone": "Asia/Shanghai",
  "current": { "temperature_2m": 6.1, "weather_code": 51, "is_day": 0 },
  "daily": {
    "time": ["2026-12-15", "2026-12-16", "2026-12-17", "2026-12-18", "2026-12-19"],
    "weather_code": [51, 61, 3, 53, 81],
    "temperature_2m_max": [6.2, 5, 6.8, 9.1, 8.7],
    "temperature_2m_min": [3.5, 3, 1.2, 4.8, 5.4]
  }
}
""".utf8)

private actor WeatherStub {
    private(set) var requests: [URL] = []
    var offline = false

    func disconnect() { offline = true }
    func fetch(_ url: URL) throws -> Data {
        requests.append(url)
        if offline { throw URLError(.notConnectedToInternet) }
        if url.host == "geocoding-api.open-meteo.com" {
            return Data("""
            {"results":[{"id":1,"name":"上海","latitude":31.22,"longitude":121.46,"country":"中国"}]}
            """.utf8)
        }
        return weatherFixture
    }
}

@MainActor
private final class WeatherLocationStub: WeatherLocating {
    var denied = false
    var result: WeatherCity?
    var onRequest: (() -> Void)?
    private(set) var requests = 0

    func currentCity() async throws -> WeatherCity {
        requests += 1
        onRequest?()
        if denied { throw WeatherLocationIssue.denied }
        guard let result else { throw WeatherLocationIssue.unavailable }
        return result
    }
}

struct WeatherTests {
    private let city = WeatherCity(id: 1, name: "上海", admin1: nil, country: "中国", latitude: 31.22, longitude: 121.46)
    // December 15 in Shanghai, December 14 in UTC.
    private let now = ISO8601DateFormatter().date(from: "2026-12-14T19:00:00Z")!

    @Test func citySearchAndFiveDayForecastUseLocalDates() async throws {
        let stub = WeatherStub()
        let client = WeatherClient { try await stub.fetch($0) }
        #expect(try await client.cities(matching: "  ").isEmpty)
        let matches = try await client.cities(matching: " 上海 ")
        #expect(matches == [city])
        var locality = city
        locality.admin2 = "绍兴市"
        #expect(locality.region == "绍兴市, 中国")
        let report = try await client.forecast(for: city, at: now)
        let requests = await stub.requests
        #expect(requests.count == 2)
        let query = URLComponents(url: requests[0], resolvingAgainstBaseURL: false)?.queryItems
        #expect(query?.contains(URLQueryItem(name: "name", value: "上海")) == true)
        #expect(requests[1].host == "api.open-meteo.com")
        #expect(requests[1].query?.contains("forecast_days=5") == true)
        #expect(requests[1].query?.contains("timezone=auto") == true)
        #expect(report.days.count == 5)
        #expect(report.days.last?.low == 5.4)
        #expect(report.temperature == 6.1)
        #expect(!report.isDay)
        #expect(report.code == 51)
        #expect(report.covers(now))
        #expect(!report.covers(now.addingTimeInterval(21 * 3600)))
        #expect(WeatherUnit.celsius.degrees(-0.2) == "0°")
        #expect(WeatherUnit.fahrenheit.degrees(0) == "32°")
    }

    @Test func invalidAndOutdatedReportsAreRejected() async {
        let malformed = String(decoding: weatherFixture, as: UTF8.self)
            .replacingOccurrences(of: "51, 61, 3, 53, 81", with: "51")
        #expect(throws: URLError.self) { try WeatherForecast(data: Data(malformed.utf8), updated: now) }
        let client = WeatherClient { _ in weatherFixture }
        await #expect(throws: URLError.self) {
            try await client.forecast(for: city, at: now.addingTimeInterval(86400))
        }
    }

    @Test @MainActor func locationIsRoundedAndExpiredFixesAreRejected() throws {
        let fix = CLLocation(latitude: 31.22495, longitude: 121.4669)
        let point = try MacWeatherLocation.approximateLocation(fix, now: fix.timestamp)
        #expect(point.coordinate.latitude == 31.2)
        #expect(point.coordinate.longitude == 121.45)
        #expect(throws: WeatherLocationIssue.unavailable) {
            try MacWeatherLocation.approximateLocation(fix, now: fix.timestamp.addingTimeInterval(400))
        }
    }

    @Test @MainActor func automaticWeatherFollowsLocationWithoutSavingIt() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let stub = WeatherStub()
        let locator = WeatherLocationStub()
        locator.result = city
        let model = WeatherModel(client: WeatherClient { try await stub.fetch($0) }, defaults: defaults, locator: locator)
        #expect(model.mode == .automatic)
        #expect(locator.requests == 0)
        model.refresh(now: now)
        model.refresh(now: now)
        await model.refreshTask?.value
        #expect(model.city == city)
        #expect(model.forecast?.days.count == 5)
        #expect(defaults.object(forKey: "todayWeather") == nil)
        model.refresh(now: now.addingTimeInterval(1799))
        #expect(model.refreshTask == nil)
        #expect(locator.requests == 1)

        let later = now.addingTimeInterval(1801)
        locator.result = WeatherCity(id: 0, name: "Hangzhou", admin1: nil, country: nil, latitude: 30.25, longitude: 120.15)
        model.refresh(now: later)
        await model.refreshTask?.value
        #expect(model.city == locator.result)
        #expect(locator.requests == 2)
        let requests = await stub.requests
        #expect(requests.count == 2)
        #expect(requests.last?.query?.contains("latitude=30.25") == true)

        locator.denied = true
        model.refresh(now: later)
        #expect(model.locationIssue == .denied)
        #expect(model.city == nil)
        #expect(model.forecast == nil)
        #expect(locator.requests == 2)
        locator.denied = false
        model.refresh(now: later)
        await model.refreshTask?.value
        #expect(model.locationIssue == nil)
        #expect(model.city == locator.result)
        #expect(model.forecast != nil)
    }

    @Test @MainActor func deniedAccessAllowsCitySearchAndKeepsManualChoiceUntilSuccess() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let stub = WeatherStub()
        let client = WeatherClient { try await stub.fetch($0) }
        let locator = WeatherLocationStub()
        let model = WeatherModel(client: client, defaults: defaults, locator: locator)
        locator.denied = true
        model.refresh(now: now)
        #expect(model.locationIssue == .denied)
        #expect(locator.requests == 0)
        #expect(await stub.requests.isEmpty)
        let choices = try await client.cities(matching: "上海")
        let selected = try #require(choices.first)
        model.select(selected, now: now)
        await model.refreshTask?.value
        #expect(model.locationIssue == nil)
        model.useCurrentLocation(now: now)
        await model.refreshTask?.value
        #expect(model.locationIssue == .denied)
        #expect(model.mode == .manual)
        #expect(model.city == city)
        #expect(model.forecast != nil)
        #expect(WeatherModel(client: client, defaults: defaults, locator: locator).city == city)
        locator.denied = false
        locator.result = city
        model.useCurrentLocation(now: now)
        await model.refreshTask?.value
        #expect(model.mode == .automatic)
        #expect(model.forecast != nil)
        #expect(defaults.object(forKey: "todayWeather") == nil)
    }

    @Test @MainActor func unavailableLocationBacksOffAndLateResultsRespectManualChanges() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let stub = WeatherStub()
        let locator = WeatherLocationStub()
        let model = WeatherModel(client: WeatherClient { try await stub.fetch($0) }, defaults: defaults, locator: locator)
        model.refresh(now: now)
        await model.refreshTask?.value
        #expect(model.locationIssue == .unavailable)
        model.refresh(now: now.addingTimeInterval(299))
        #expect(model.refreshTask == nil)
        #expect(await stub.requests.isEmpty)

        locator.result = WeatherCity(id: 0, name: "Other", admin1: nil, country: nil, latitude: 12, longitude: 34)
        locator.onRequest = { [weak model] in model?.select(city, now: now) }
        model.useCurrentLocation(now: now)
        let automatic = model.refreshTask
        await automatic?.value
        await model.refreshTask?.value
        #expect(locator.requests == 2)
        #expect(model.mode == .manual)
        #expect(model.city == city)
        #expect(model.forecast != nil)
        #expect(await stub.requests.count == 1)
    }

    @Test @MainActor func legacyCityIsStillManualAndTurningOffPersists() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let stub = WeatherStub()
        let client = WeatherClient { try await stub.fetch($0) }
        struct OldSelection: Encodable { let city: WeatherCity }
        defaults.set(try JSONEncoder().encode(OldSelection(city: city)), forKey: "todayWeather")
        let locator = WeatherLocationStub()
        let model = WeatherModel(client: client, defaults: defaults, locator: locator)
        #expect(model.mode == .manual)
        #expect(model.refreshTask == nil)
        #expect(await stub.requests.isEmpty)
        model.refresh(now: now)
        await model.refreshTask?.value
        #expect(await stub.requests.count == 1)
        let restored = WeatherModel(client: client, defaults: defaults, locator: locator)
        #expect(restored.city == city)
        #expect(restored.forecast?.days.count == 5)
        restored.refresh(now: now.addingTimeInterval(1799))
        #expect(restored.refreshTask == nil)
        await stub.disconnect()
        restored.refresh(now: now.addingTimeInterval(1801))
        await restored.refreshTask?.value
        #expect(restored.failed)
        #expect(restored.forecast?.temperature == 6.1)
        restored.refresh(now: now.addingTimeInterval(1850))
        #expect(restored.refreshTask == nil)
        restored.refresh(force: true, now: now.addingTimeInterval(1850))
        await restored.refreshTask?.value
        #expect(await stub.requests.count == 3)
        restored.refresh(now: now.addingTimeInterval(86400))
        await restored.refreshTask?.value
        #expect(restored.forecast == nil)
        restored.select(nil)
        let empty = WeatherModel(client: client, defaults: defaults, locator: locator)
        empty.refresh(force: true, now: now)
        #expect(empty.mode == .off)
        #expect(empty.city == nil)
        #expect(empty.forecast == nil)
        #expect(empty.refreshTask == nil)
        #expect(locator.requests == 0)
        locator.result = city
        empty.useCurrentLocation(now: now)
        await empty.refreshTask?.value
        #expect(empty.mode == .automatic)
        #expect(empty.city == city)
        #expect(locator.requests == 1)
    }

    @Test @MainActor func changingCityDiscardsThePreviousRequest() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let other = WeatherCity(id: 2, name: "Other", admin1: nil, country: nil, latitude: 12, longitude: 34)
        let client = WeatherClient { url in
            if url.query?.contains("latitude=12.0") == true { throw URLError(.notConnectedToInternet) }
            return weatherFixture
        }
        let model = WeatherModel(client: client, defaults: defaults)
        model.select(city, now: now)
        let first = model.refreshTask
        model.select(other, now: now)
        await first?.value
        await model.refreshTask?.value
        #expect(model.city == other)
        #expect(model.failed)
        #expect(model.forecast == nil)
    }
}
