import SwiftUI

enum WeatherUnit: String, CaseIterable {
    case celsius = "°C"
    case fahrenheit = "°F"

    func degrees(_ celsius: Double) -> String {
        let value = (self == .celsius ? celsius : celsius * 1.8 + 32).rounded()
        return (value == 0 ? "0" : value.formatted(.number.precision(.fractionLength(0)))) + "°"
    }
}

private struct Sky: View {
    let label: String
    let symbol: String
    let size: CGFloat

    init(_ code: Int, day: Bool = true, size: CGFloat) {
        self.size = size
        // WMO weather codes returned by the forecast API.
        (label, symbol) = switch code {
        case 0: ("Clear", day ? "sun.max.fill" : "moon.stars.fill")
        case 1: (day ? "Mostly sunny" : "Mostly clear", day ? "sun.max.fill" : "moon.fill")
        case 2: ("Partly cloudy", day ? "cloud.sun.fill" : "cloud.moon.fill")
        case 3: ("Overcast", "cloud.fill")
        case 45, 48: ("Fog", "cloud.fog.fill")
        case 51...55: ("Drizzle", "cloud.drizzle.fill")
        case 56, 57, 66, 67: ("Freezing rain", "cloud.sleet.fill")
        case 61, 63: ("Rain", "cloud.rain.fill")
        case 65: ("Heavy rain", "cloud.heavyrain.fill")
        case 71...77, 85, 86: ("Snow", "cloud.snow.fill")
        case 80...82: ("Showers", "cloud.rain.fill")
        case 95, 96, 99: ("Thunderstorms", "cloud.bolt.rain.fill")
        default: ("Unknown", "questionmark.circle")
        }
    }

    var body: some View {
        let cloud = Ink.pair(0x5680BD, 0xB0CEFF)
        let clearSky = symbol.hasPrefix("sun") || symbol.hasPrefix("moon")
        let light = symbol.contains("moon") ? Ink.violet : Ink.sun
        let accent = symbol.contains("sun") || symbol.contains("moon") || symbol.contains("bolt") ? light : Ink.blue
        Image(systemName: symbol)
            .symbolRenderingMode(.palette)
            .foregroundStyle(clearSky ? light : cloud, accent, Ink.blue)
            .font(.system(size: size, weight: .medium))
            .frame(width: size * 1.4, height: size * 1.15)
            .accessibilityLabel(label)
    }
}

struct WeatherSummary: View {
    let model: WeatherModel
    let width: CGFloat
    @AppStorage("weatherUnit") private var unit = WeatherUnit.celsius
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            Group {
                if let city = model.city, let report = model.forecast {
                    forecast(city: city, report: report)
                } else {
                    placeholder
                }
            }
            .lineLimit(1)
            .frame(minHeight: 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibleSummary)
        .popover(isPresented: $showing) { WeatherPanel(model: model, unit: $unit) }
        .onAppear { if NSApp.isActive { model.refresh() } }
        .onDisappear { model.stopLocating() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refresh()
        }
        .onReceive(Timer.publish(every: 300, on: .main, in: .common).autoconnect()) { _ in
            if NSApp.isActive { model.refresh() }
        }
    }

    private var accessibleSummary: String {
        guard let city = model.city else { return "\(placeholderTitle). \(placeholderAction)" }
        guard let report = model.forecast else { return model.failed ? "Retry weather for \(city.name)" : "Loading weather" }
        let sky = Sky(report.code, day: report.isDay, size: 16)
        let source = model.mode == .automatic ? "Current location" : "Selected city"
        return "\(source), \(city.name), \(sky.label), \(unit.degrees(report.temperature)). Open five-day forecast."
    }

    private var placeholderTitle: String {
        if let city = model.city { return city.name }
        if model.locationIssue == .denied { return "Location off" }
        if model.mode == .automatic { return "Local weather" }
        return "Weather"
    }

    private var placeholderAction: String {
        if model.isLocating { return "Locating…" }
        if model.refreshTask != nil { return "Updating…" }
        return model.city == nil ? "Choose city" : "View details"
    }

    private var placeholder: some View {
        HStack(spacing: 6) {
            if model.refreshTask != nil || model.isLocating { ProgressView().controlSize(.small) }
            else { Sky(2, size: 17) }
            Text(width >= 420 ? placeholderTitle : "Weather")
                .font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.secondary)
            if width >= 620 {
                Text(placeholderAction).font(.callout).foregroundStyle(Ink.blue)
            }
            chevron
        }
        .actionHint(model.city == nil ? "Use your current location or choose a city" : "View weather details")
    }

    private var chevron: some View {
        Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
            .foregroundStyle(Ink.muted)
    }

    private func forecast(city: WeatherCity, report: WeatherForecast) -> some View {
        HStack(spacing: width >= 1080 ? 20 : 12) {
            HStack(spacing: 6) {
                Sky(report.code, day: report.isDay, size: 18)
                if width >= 390 {
                    let name = Text(city.name)
                    ViewThatFits(in: .horizontal) {
                        name.frame(maxWidth: 145, alignment: .leading).fixedSize()
                        name
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Ink.secondary)
                }
                Text(unit.degrees(report.temperature) + (unit == .celsius ? "C" : "F"))
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(Ink.text).fixedSize()
                if model.failed {
                    Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Ink.amber)
                }
                chevron
            }
            .actionHint(model.failed ? "Showing saved weather · Open to refresh" : "View five-day forecast or change location")
            if width >= 700 {
                ViewThatFits(in: .horizontal) {
                    forecastDays(report, count: 4, lows: true)
                    forecastDays(report, count: 4, lows: false)
                    forecastDays(report, count: 2, lows: false)
                    Color.clear.frame(width: 0, height: 1)
                }
            }
        }
    }

    private func forecastDays(_ report: WeatherForecast, count: Int, lows: Bool) -> some View {
        HStack(spacing: width >= 1080 ? 20 : 12) {
            Rectangle().fill(Ink.border).frame(width: 1, height: 18)
            ForEach(report.days.dropFirst().prefix(count)) { day in
                HStack(spacing: 5) {
                    Text(report.weekday(day)).foregroundStyle(Ink.muted)
                    Sky(day.code, size: 14)
                    Text(unit.degrees(day.high)).fontWeight(.semibold).foregroundStyle(Ink.secondary)
                    if lows { Text(unit.degrees(day.low)).foregroundStyle(Ink.muted) }
                }
                .help("\(report.weekday(day)) · \(Sky(day.code, size: 16).label) · \(unit.degrees(day.high)) / \(unit.degrees(day.low))")
            }
        }
        .font(.system(size: 12, weight: .medium)).fixedSize()
    }
}

struct WeatherPanel: View {
    let model: WeatherModel
    @Binding var unit: WeatherUnit
    @State private var changingCity = false
    @Environment(\.dismiss) private var dismiss

    private var automatic: Bool { model.mode == .automatic }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let city = model.city, !changingCity {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(city.name).font(.title3.bold()).lineLimit(1).help(city.region)
                        Label(automatic ? "Current location" : "Selected city",
                              systemImage: automatic ? "location.fill" : "mappin")
                            .font(.caption).foregroundStyle(automatic ? Ink.blue : Ink.muted)
                    }
                    Spacer(minLength: 0)
                    Picker("Unit", selection: $unit) {
                        ForEach(WeatherUnit.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 88)
                    IconButton("arrow.clockwise", model.refreshTask == nil ? "Refresh weather" : "Updating weather…") {
                        model.refresh(force: true)
                    }
                        .disabled(model.refreshTask != nil)
                }
                if let report = model.forecast {
                    let current = Sky(report.code, day: report.isDay, size: 26)
                    HStack {
                        current
                        Text(unit.degrees(report.temperature)).font(.title.bold())
                        Text(current.label).foregroundStyle(Ink.secondary)
                    }
                    Rule()
                    ForEach(report.days) { day in
                        let sky = Sky(day.code, size: 17)
                        HStack(spacing: 6) {
                            Text(day.id == report.days.first?.id ? "Today" : report.weekday(day))
                                .fontWeight(.medium).frame(width: 55, alignment: .leading)
                            sky.accessibilityHidden(true)
                            Text(sky.label).foregroundStyle(Ink.secondary)
                            Spacer(minLength: 0)
                            Text(unit.degrees(day.high)).fontWeight(.semibold)
                            Text(unit.degrees(day.low)).foregroundStyle(Ink.muted)
                                .frame(width: 38, alignment: .trailing)
                        }
                        .monospacedDigit()
                    }
                    let status = model.failed ? "Couldn’t refresh. Saved" : "Updated"
                    Text("\(status) \(report.updated.formatted(date: .omitted, time: .shortened))")
                        .font(.caption).foregroundStyle(model.failed ? Ink.amber : Ink.muted)
                } else if model.refreshTask != nil {
                    ProgressView("Getting forecast…").controlSize(.small).frame(maxWidth: .infinity)
                } else {
                    Text("Weather unavailable. Check your connection and try refreshing.")
                        .foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Rule()
                if !automatic || model.locationIssue != nil || model.isLocating { locationControl }
                HStack {
                    Button(automatic ? "Choose city…" : "Change city…") { changingCity = true }
                    Spacer()
                    turnOff
                }
            } else {
                HStack {
                    Text("Weather location").font(.headline)
                    Spacer()
                    if model.city != nil {
                        Button("Cancel") { changingCity = false }.buttonStyle(.link)
                    } else if model.mode != .off {
                        turnOff
                    }
                }
                locationControl
                CitySearch(model: model, editing: $changingCity)
            }
            Rule()
            HStack(spacing: 5) {
                Link("Weather by Open-Meteo", destination: URL(string: "https://open-meteo.com/")!)
                Text("·")
                Link("GeoNames", destination: URL(string: "https://www.geonames.org/")!)
                Spacer()
                Link("CC BY 4.0", destination: URL(string: "https://creativecommons.org/licenses/by/4.0/")!)
            }
            .font(.caption)
        }
        .padding(16)
        .frame(width: 342)
        .foregroundStyle(Ink.text)
        .background(InspectorSurface())
    }

    private var turnOff: some View {
        Button("Turn off weather") { model.select(nil); dismiss() }.buttonStyle(.link)
    }

    @ViewBuilder private var locationControl: some View {
        if model.isLocating {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Finding your location…").foregroundStyle(Ink.secondary)
            }
        } else if model.locationIssue == .denied {
            VStack(alignment: .leading, spacing: 6) {
                Label("Location access is off", systemImage: "location.slash")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.amber)
                Text("Enter a city or allow \(AppBrand.name) in System Settings → Privacy & Security → Location Services.")
                    .font(.callout).foregroundStyle(Ink.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Try again") { useLocation() }.buttonStyle(.link)
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                if model.locationIssue == .unavailable {
                    Text("Couldn’t find your location. Try again or choose a city.")
                        .font(.callout).foregroundStyle(Ink.amber).fixedSize(horizontal: false, vertical: true)
                }
                Button(action: useLocation) {
                    Label("Use current location", systemImage: "location.fill")
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.blue)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background(Ink.soft, in: RoundedRectangle(cornerRadius: 9))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Use approximate coordinates for the city name and forecast")
            }
        }
    }

    private func useLocation() {
        changingCity = false
        model.useCurrentLocation()
    }
}

private struct CitySearch: View {
    let model: WeatherModel
    @Binding var editing: Bool
    @State private var query = ""
    @State private var results: [WeatherCity]?
    @State private var failed = false
    @State private var request: Task<Void, Never>?
    @FocusState private var focused: Bool

    var body: some View {
        HStack {
            TextField("City name", text: $query)
                .focused($focused)
                .onSubmit(search)
                .onAppear { focused = true }
                .onChange(of: query) { _, text in
                    if !text.isEmpty { editing = true }
                    reset()
                }
            Button("Search", action: search)
                .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).count < 2 || request != nil)
        }
        .onDisappear { request?.cancel() }
        if request != nil {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity)
        } else if failed {
            Text("Couldn’t search. Check your connection and try again.").foregroundStyle(Ink.danger)
        } else if let results {
            if results.isEmpty {
                Text("No cities found. Try another spelling.").foregroundStyle(Ink.secondary)
            }
            ForEach(results) { city in
                Button {
                    model.select(city)
                    editing = false
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(city.name).fontWeight(.semibold)
                            Text(city.region).font(.caption).foregroundStyle(Ink.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(Ink.blue)
                    }
                    .lineLimit(1).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        } else {
            Text("Open-Meteo receives your city search and the forecast coordinates. Automatic location uses rounded coordinates.")
                .font(.callout).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func reset() {
        request?.cancel()
        request = nil
        results = nil
        failed = false
    }

    private func search() {
        let name = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.count >= 2, request == nil else { return }
        reset()
        request = Task {
            do {
                let cities = try await model.client.cities(matching: name)
                guard !Task.isCancelled else { return }
                results = cities
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
            }
            request = nil
        }
    }
}
