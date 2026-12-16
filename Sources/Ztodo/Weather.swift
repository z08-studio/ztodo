import Foundation
import Observation

struct WeatherCity: Codable, Identifiable, Equatable, Sendable {
    let id: Int
    let name: String
    let admin1: String?
    var admin2: String?
    let country: String?
    let latitude: Double
    let longitude: Double

    var region: String {
        [admin2 == admin1 ? nil : admin2, admin1, country]
            .compactMap { $0 }
            .filter { $0 != name }
            .joined(separator: ", ")
    }
}

struct WeatherForecast: Codable, Sendable {
    struct Day: Codable, Identifiable {
        let date: Date
        let code: Int
        let high: Double
        let low: Double
        var id: Date { date }
    }

    let timeZone: TimeZone
    let updated: Date
    let temperature: Double
    let code: Int
    let isDay: Bool
    let days: [Day]

    func covers(_ now: Date) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return days.first.map { calendar.isDate($0.date, inSameDayAs: now) } ?? false
    }

    func weekday(_ day: Day) -> String {
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated)
        style.timeZone = timeZone
        return day.date.formatted(style)
    }

    // Open-Meteo returns parallel arrays of civil dates and measurements in the city's time zone.
    init(data: Data, updated: Date) throws {
        struct Response: Decodable {
            struct Current: Decodable {
                let temperature_2m: Double
                let weather_code: Int
                let is_day: Int
            }
            struct Daily: Decodable {
                let time: [String]
                let weather_code: [Int]
                let temperature_2m_max: [Double]
                let temperature_2m_min: [Double]
            }
            let timezone: String
            let current: Current
            let daily: Daily
        }

        let response = try JSONDecoder().decode(Response.self, from: data)
        let daily = response.daily
        let count = daily.time.count
        guard let zone = TimeZone(identifier: response.timezone), count == 5,
              daily.weather_code.count == count, daily.temperature_2m_min.count == count,
              daily.temperature_2m_max.count == count else { throw URLError(.cannotParseResponse) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = zone
        formatter.dateFormat = "yyyy-MM-dd"
        timeZone = zone
        self.updated = updated
        temperature = response.current.temperature_2m
        code = response.current.weather_code
        isDay = response.current.is_day == 1
        days = try daily.time.indices.map { index in
            guard let date = formatter.date(from: daily.time[index]) else { throw URLError(.cannotParseResponse) }
            return Day(date: date, code: daily.weather_code[index], high: daily.temperature_2m_max[index],
                       low: daily.temperature_2m_min[index])
        }
    }
}

struct WeatherClient: Sendable {
    private static let session = URLSession(configuration: .ephemeral)

    var fetch: @Sendable (URL) async throws -> Data = { url in
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.httpShouldHandleCookies = false
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    func cities(matching text: String) async throws -> [WeatherCity] {
        struct Results: Decodable { let results: [WeatherCity]? }
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.count >= 2 else { return [] }
        let language = name.unicodeScalars.contains { $0.properties.isIdeographic }
            ? "zh" : (Locale.current.language.languageCode?.identifier ?? "en")
        let url = URL(string: "https://geocoding-api.open-meteo.com/v1/search")!.appending(queryItems: [
            URLQueryItem(name: "name", value: name),
            URLQueryItem(name: "count", value: "5"),
            URLQueryItem(name: "language", value: language)
        ])
        let data = try await fetch(url)
        return try JSONDecoder().decode(Results.self, from: data).results ?? []
    }

    func forecast(for city: WeatherCity, at now: Date) async throws -> WeatherForecast {
        let url = URL(string: "https://api.open-meteo.com/v1/forecast")!.appending(queryItems: [
            URLQueryItem(name: "latitude", value: String(city.latitude)),
            URLQueryItem(name: "longitude", value: String(city.longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,is_day"),
            URLQueryItem(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "5")
        ])
        let data = try await fetch(url)
        let forecast = try WeatherForecast(data: data, updated: now)
        guard forecast.covers(now) else { throw URLError(.cannotParseResponse) }
        return forecast
    }
}

@MainActor @Observable
final class WeatherModel {
    enum Mode: String, Codable { case automatic, manual, off }

    private struct Selection: Codable {
        // Selections saved before automatic location always represent manual choices.
        var mode: Mode?
        var city: WeatherCity?
        var forecast: WeatherForecast?
    }

    let client: WeatherClient
    private let locator: any WeatherLocating
    private let defaults: UserDefaults
    private let key = "todayWeather"
    private var selection = Selection(mode: .automatic)
    private var lastFailure: Date?
    var failed: Bool { lastFailure != nil }
    private(set) var refreshTask: Task<Void, Never>?
    private(set) var isLocating = false
    private(set) var locationIssue: WeatherLocationIssue?

    var mode: Mode { selection.mode ?? (selection.city == nil ? .off : .manual) }
    var city: WeatherCity? { selection.city }
    var forecast: WeatherForecast? { selection.forecast }

    init(client: WeatherClient = WeatherClient(), defaults: UserDefaults = .standard,
         locator: any WeatherLocating = MacWeatherLocation()) {
        self.client = client
        self.defaults = defaults
        self.locator = locator
        if let data = defaults.data(forKey: key) {
            selection = (try? JSONDecoder().decode(Selection.self, from: data)) ?? Selection(mode: .off)
        }
    }

    private func cancelRefresh() {
        refreshTask?.cancel()
        refreshTask = nil
        isLocating = false
        locationIssue = nil
        lastFailure = nil
    }

    func stopLocating() {
        if isLocating { cancelRefresh() }
    }

    func select(_ city: WeatherCity?, now: Date = Date()) {
        cancelRefresh()
        selection = Selection(mode: city == nil ? .off : .manual, city: city)
        save()
        refresh(now: now)
    }

    func useCurrentLocation(now: Date = Date()) {
        cancelRefresh()
        // Keep a manually chosen city until a location fix actually succeeds.
        if mode == .off {
            selection = Selection(mode: .automatic)
            save()
        }
        guard !locator.denied else {
            locationFailed(.denied, now: now)
            return
        }
        request(automatic: true, now: now)
    }

    func refresh(force: Bool = false, now: Date = Date()) {
        guard mode != .off else { return }
        if mode == .automatic && locator.denied {
            cancelRefresh()
            locationFailed(.denied, now: now)
            return
        }
        guard refreshTask == nil else { return }
        if let forecast {
            if !forecast.covers(now) {
                selection.forecast = nil
                save()
            } else if !force && (0..<1800).contains(now.timeIntervalSince(forecast.updated)) {
                return
            }
        }
        if !force, locationIssue != .denied, let lastFailure, (0..<300).contains(now.timeIntervalSince(lastFailure)) { return }
        request(automatic: mode == .automatic, now: now)
    }

    private func request(automatic: Bool, now: Date) {
        isLocating = automatic
        locationIssue = nil
        refreshTask = Task { [client, locator, weak self] in
            defer {
                if !Task.isCancelled {
                    self?.isLocating = false
                    self?.refreshTask = nil
                }
            }
            guard !Task.isCancelled else { return }
            if automatic {
                do {
                    let detected = try await locator.currentCity()
                    guard !Task.isCancelled, let self else { return }
                    let samePlace = city?.latitude == detected.latitude && city?.longitude == detected.longitude
                    let previous = samePlace && forecast?.covers(now) == true ? forecast : nil
                    selection = Selection(mode: .automatic, city: detected, forecast: previous)
                    isLocating = false
                    save()
                } catch {
                    guard !Task.isCancelled else { return }
                    self?.locationFailed(error as? WeatherLocationIssue ?? .unavailable, now: now)
                    return
                }
            }
            guard !Task.isCancelled, let city = self?.city else { return }
            do {
                let result = try await client.forecast(for: city, at: now)
                guard !Task.isCancelled else { return }
                if automatic && locator.denied {
                    self?.locationFailed(.denied, now: now)
                    return
                }
                self?.selection.forecast = result
                self?.lastFailure = nil
                self?.save()
            } catch {
                guard !Task.isCancelled else { return }
                self?.lastFailure = now
            }
        }
    }

    private func locationFailed(_ issue: WeatherLocationIssue, now: Date) {
        locationIssue = issue
        guard mode == .automatic else { return }
        lastFailure = now
        if issue == .denied { selection = Selection(mode: .automatic) }
    }

    private func save() {
        // Automatic is the default. Keep detected locations in memory only.
        if mode != .automatic, let data = try? JSONEncoder().encode(selection) {
            defaults.set(data, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }
}
