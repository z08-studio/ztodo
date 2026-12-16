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
    let expanded: Bool
    let short: Bool
    @AppStorage("weatherUnit") private var unit = WeatherUnit.celsius
    @State private var showing = false

    private var small: Bool { !expanded && (short || width < 240) }
    private var roomy: Bool { expanded && width >= 405 && !short }
    private var inset: CGFloat { expanded ? 18 : width > 240 ? 14 : 8 }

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
            .padding(.leading, inset)
            .frame(maxWidth: .infinity, alignment: .leading)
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
        if model.mode == .automatic && expanded { return "Local weather" }
        return expanded ? "5-day forecast" : "Weather"
    }

    private var placeholderAction: String {
        if model.isLocating { return "Locating…" }
        if model.refreshTask != nil { return "Updating…" }
        return model.city == nil ? "Choose city" : "View details"
    }

    private var placeholder: some View {
        HStack(spacing: expanded ? 16 : 8) {
            if model.refreshTask != nil {
                ProgressView().controlSize(.small)
            } else {
                Sky(2, size: expanded ? 40 : small ? 20 : 28)
            }
            VStack(alignment: .leading, spacing: small ? 2 : 5) {
                Text(placeholderTitle)
                    .font(.system(size: expanded ? 17 : 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Ink.text)
                HStack(spacing: 4) {
                    Text(placeholderAction)
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                }
                .font(.system(size: small ? 11 : 13, weight: .medium)).foregroundStyle(Ink.blue)
            }
            .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: expanded ? .center : .leading)
        .actionHint(model.city == nil ? "Use your current location or choose a city" : "View weather details")
    }

    private func forecast(city: WeatherCity, report: WeatherForecast) -> some View {
        let count = min(4, max(0, Int((width - inset - 114) / 48)))
        let sky = Sky(report.code, day: report.isDay, size: roomy ? 37 : expanded ? 32 : small ? 18 : 22)
        return HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: expanded ? 6 : 3) {
                HStack(spacing: 4) {
                    if expanded {
                        Image(systemName: model.mode == .automatic ? "location.fill" : "mappin")
                            .font(.system(size: 11)).foregroundStyle(Ink.blue)
                    }
                    Text(city.name).truncationMode(.tail)
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                }
                .font(.system(size: roomy ? 15 : expanded ? 14 : 12, weight: .semibold))
                .foregroundStyle(Ink.secondary)
                HStack(spacing: 4) {
                    sky
                    Text(unit.degrees(report.temperature) + (unit == .celsius ? "C" : "F"))
                        .font(.system(size: roomy ? 30 : expanded ? 26 : small ? 15 : 18, weight: .bold, design: .rounded))
                        .foregroundStyle(Ink.text).minimumScaleFactor(0.75)
                    if model.failed {
                        Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Ink.amber)
                    }
                }
                if expanded {
                    ViewThatFits(in: .horizontal) {
                        if let today = report.days.first, roomy {
                            Text("\(sky.label) · \(unit.degrees(today.high)) / \(unit.degrees(today.low))")
                                .fixedSize()
                        }
                        Text(sky.label).minimumScaleFactor(0.85)
                    }
                    .font(.system(size: roomy ? 13 : 12.5, weight: .medium)).foregroundStyle(Ink.secondary)
                }
            }
            .actionHint(model.failed ? "Showing saved weather · Open to refresh" : "View five-day forecast or change location")
            .frame(width: count > 0 ? min(176, (width - inset) * 0.34 + (count < 4 ? 24 : 0)) : nil,
                   alignment: .leading)
            ForEach(report.days.dropFirst().prefix(count)) { day in
                VStack(spacing: roomy ? 9 : expanded ? 7 : 3) {
                    Text(report.weekday(day))
                        .font(.system(size: roomy ? 14 : expanded ? 12.5 : 11.5, weight: .medium))
                        .foregroundStyle(Ink.secondary)
                    if small {
                        HStack(spacing: 3) {
                            Sky(day.code, size: 14)
                            Text(unit.degrees(day.high)).font(.system(size: 11, weight: .medium))
                        }
                    } else {
                        Sky(day.code, size: roomy ? 25 : expanded ? 22 : 17)
                        HStack(spacing: roomy ? 6 : 3) {
                            Text(unit.degrees(day.high)).fontWeight(.semibold)
                            Text(unit.degrees(day.low)).foregroundStyle(Ink.muted)
                        }
                        .font(.system(size: roomy ? 13.5 : expanded ? 12 : 11))
                        .minimumScaleFactor(0.72)
                    }
                }
                .frame(maxWidth: .infinity)
                .help("\(report.weekday(day)) · \(Sky(day.code, size: 16).label) · \(unit.degrees(day.high)) / \(unit.degrees(day.low))")
            }
        }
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
