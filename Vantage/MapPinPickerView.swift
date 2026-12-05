import SwiftUI
import MapKit
import CoreLocation

struct PinDraft {
    var name: String
    var kind: PinKind
    var coordinate: CLLocationCoordinate2D
    var address: String
}

enum PinPickerMode: Equatable {
    case location
    case venuePins(eventID: UUID)
}

struct MapPinPickerView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    let mode: PinPickerMode
    let onConfirmLocation: ((PinDraft) -> Void)?

    @State private var position: MapCameraPosition
    @State private var center: CLLocationCoordinate2D
    @State private var isMoving = false
    @State private var address = "Locating…"
    @State private var searchText = ""
    @State private var results: [MKMapItem] = []
    @State private var isSearching = false
    @State private var suppressSearch = false
    @State private var kind: PinKind = .parking
    @State private var pinName = ""
    @State private var selectedPlaceName = ""
    @State private var savedCount = 0
    @State private var geocodeTask: Task<Void, Never>?
    @State private var searchTask: Task<Void, Never>?
    @FocusState private var searchFocused: Bool

    init(mode: PinPickerMode, initialCoordinate: CLLocationCoordinate2D, onConfirmLocation: ((PinDraft) -> Void)? = nil) {
        self.mode = mode
        self.onConfirmLocation = onConfirmLocation
        _position = State(initialValue: .region(MKCoordinateRegion(center: initialCoordinate, latitudinalMeters: 700, longitudinalMeters: 700)))
        _center = State(initialValue: initialCoordinate)
    }

    private var eventID: UUID? {
        if case .venuePins(let id) = mode {
            return id
        }
        return nil
    }

    private var existingPins: [VenuePin] {
        guard let eventID else { return [] }
        return appState.pins(for: eventID)
    }

    private var suggestedName: String {
        guard let eventID else { return "" }
        return appState.suggestedPinName(eventID: eventID, kind: kind)
    }

    private var pinColor: Color {
        eventID == nil ? VColor.accent : kind.color
    }

    private var pinSymbol: String {
        eventID == nil ? "star.fill" : kind.systemImage
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                searchBar

                ZStack(alignment: .top) {
                    mapView

                    if !results.isEmpty {
                        resultsList
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: results.count)

                bottomPanel
            }
            .background(VColor.background.ignoresSafeArea())
            .navigationTitle(eventID == nil ? "Set Venue Location" : "Drop Venue Pins")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(eventID == nil ? "Cancel" : "Close") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(eventID == nil ? "Use Pin" : "Done") {
                        if eventID == nil {
                            confirm()
                        } else {
                            dismiss()
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(eventID == nil && isMoving)
                }
            }
        }
        .sensoryFeedback(.success, trigger: savedCount)
        .toastHost()
        .onAppear {
            reverseGeocode(center)
        }
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(VColor.gray)
            TextField("Search venue, landmark or city", text: $searchText)
                .focused($searchFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .onSubmit {
                    runSearch(immediate: true)
                }
            if isSearching {
                ProgressView()
                    .controlSize(.small)
            } else if !searchText.isEmpty {
                Button {
                    searchText = ""
                    results = []
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(VColor.gray)
                }
                .buttonStyle(.plain)
            }
        }
        .font(.system(size: 15))
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(VColor.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(VColor.hair, lineWidth: 1))
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .onChange(of: searchText) { _, _ in
            runSearch(immediate: false)
        }
    }

    private var resultsList: some View {
        VStack(spacing: 0) {
            ForEach(results, id: \.self) { item in
                Button {
                    select(item)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "mappin.circle.fill")
                            .font(.system(size: 22))
                            .foregroundStyle(VColor.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name ?? "Unknown place")
                                .font(.system(size: 14.5, weight: .semibold))
                                .foregroundStyle(VColor.text)
                                .lineLimit(1)
                            Text(item.placemark.title ?? "")
                                .font(.system(size: 12))
                                .foregroundStyle(VColor.gray)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if item != results.last {
                    Rectangle()
                        .fill(VColor.hair)
                        .frame(height: 1)
                        .padding(.leading, 48)
                }
            }
        }
        .background(VColor.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.15), radius: 14, y: 8)
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }

    private var mapView: some View {
        Map(position: $position) {
            UserAnnotation()
            ForEach(existingPins) { pin in
                Annotation(pin.name, coordinate: pin.point.coordinate) {
                    PinBadge(kind: pin.kind, size: 28)
                }
            }
        }
        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .including([.parking, .stadium, .university, .theater])))
        .mapControls {
            MapUserLocationButton()
            MapCompass()
            MapScaleView()
        }
        .onMapCameraChange(frequency: .continuous) { context in
            center = context.region.center
            if !isMoving {
                withAnimation(.spring(response: 0.22, dampingFraction: 0.7)) {
                    isMoving = true
                }
            }
        }
        .onMapCameraChange(frequency: .onEnd) { context in
            center = context.region.center
            withAnimation(.spring(response: 0.38, dampingFraction: 0.45)) {
                isMoving = false
            }
            reverseGeocode(context.region.center)
        }
        .overlay {
            CenterPinMarker(color: pinColor, symbol: pinSymbol, isLifted: isMoving)
                .allowsHitTesting(false)
        }
    }

    private var bottomPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "mappin.and.ellipse")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(pinColor)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(isMoving ? "Moving pin…" : address)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(VColor.text)
                        .lineLimit(2)
                        .contentTransition(.opacity)
                    Text(GeoPoint(center).formatted)
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundStyle(VColor.gray)
                }
                Spacer(minLength: 0)
            }

            if eventID != nil {
                Picker("Pin type", selection: $kind) {
                    ForEach(PinKind.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)

                HStack(spacing: 10) {
                    Image(systemName: kind.systemImage)
                        .foregroundStyle(kind.color)
                        .frame(width: 20)
                    TextField(suggestedName, text: $pinName)
                        .submitLabel(.done)
                        .onSubmit(confirm)
                }
                .font(.system(size: 15))
                .padding(12)
                .background(VColor.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(VColor.hair, lineWidth: 1))

                Text(savedCount > 0
                     ? "\(savedCount) pin\(savedCount == 1 ? "" : "s") saved now · \(existingPins.count) on this event"
                     : "Drag the map under the pin, name it, then confirm. Add as many as you need.")
                    .font(.system(size: 12))
                    .foregroundStyle(VColor.gray)
            }

            Button(action: confirm) {
                Label(eventID == nil ? "Confirm Pin Location" : "Confirm \(kind.title) Pin", systemImage: "checkmark.circle.fill")
            }
            .buttonStyle(FilledActionStyle(fill: eventID == nil ? VColor.primaryButton : kind.color, foreground: eventID == nil ? VColor.primaryButtonText : .white))
            .disabled(isMoving)
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .padding(.bottom, 12)
        .background(VColor.card)
        .animation(.easeInOut(duration: 0.2), value: kind)
    }

    private func confirm() {
        let coordinate = center
        let resolvedAddress = (address == "Locating…" || address == "Moving pin…") ? "" : address
        if let eventID {
            let typed = pinName.trimmed
            let finalName = typed.isEmpty ? suggestedName : typed
            appState.addPin(eventID: eventID, name: finalName, kind: kind, coordinate: coordinate, address: resolvedAddress)
            savedCount += 1
            pinName = ""
            appState.showToast("Saved \(finalName)", icon: kind == .parking ? "parkingsign.circle.fill" : "door.left.hand.open")
        } else {
            onConfirmLocation?(PinDraft(name: selectedPlaceName, kind: .gate, coordinate: coordinate, address: resolvedAddress))
            dismiss()
        }
    }

    private func select(_ item: MKMapItem) {
        let coordinate = item.placemark.coordinate
        if let name = item.name, name != searchText {
            suppressSearch = true
            searchText = name
        }
        selectedPlaceName = item.name ?? ""
        results = []
        searchFocused = false
        withAnimation(.easeInOut(duration: 0.6)) {
            position = .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 600, longitudinalMeters: 600))
        }
    }

    private func runSearch(immediate: Bool) {
        if suppressSearch {
            suppressSearch = false
            return
        }
        searchTask?.cancel()
        let query = searchText.trimmed
        guard query.count >= 2 else {
            results = []
            isSearching = false
            return
        }
        let region = MKCoordinateRegion(center: center, latitudinalMeters: 40_000, longitudinalMeters: 40_000)
        searchTask = Task {
            if !immediate {
                try? await Task.sleep(for: .milliseconds(350))
            }
            guard !Task.isCancelled else { return }
            isSearching = true
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = query
            request.region = region
            let response = try? await MKLocalSearch(request: request).start()
            guard !Task.isCancelled else { return }
            isSearching = false
            results = Array((response?.mapItems ?? []).prefix(6))
            if results.isEmpty, immediate {
                appState.showToast("No places found for “\(query)”", icon: "magnifyingglass")
            }
        }
    }

    private func reverseGeocode(_ coordinate: CLLocationCoordinate2D) {
        geocodeTask?.cancel()
        geocodeTask = Task {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
            let placemarks = try? await CLGeocoder().reverseGeocodeLocation(location)
            guard !Task.isCancelled else { return }
            address = Self.describe(placemarks?.first) ?? "Pinned location"
        }
    }

    private static func describe(_ placemark: CLPlacemark?) -> String? {
        guard let placemark else { return nil }
        var parts: [String] = []
        for value in [placemark.name, placemark.thoroughfare, placemark.subLocality, placemark.locality] {
            if let value, !value.isEmpty, !parts.contains(value) {
                parts.append(value)
            }
        }
        return parts.isEmpty ? nil : parts.prefix(3).joined(separator: ", ")
    }
}

struct CenterPinMarker: View {
    let color: Color
    let symbol: String
    let isLifted: Bool

    var body: some View {
        ZStack {
            Ellipse()
                .fill(.black.opacity(isLifted ? 0.16 : 0.32))
                .frame(width: isLifted ? 10 : 16, height: isLifted ? 4 : 6)
                .blur(radius: 1)

            VStack(spacing: 0) {
                ZStack {
                    Circle()
                        .fill(color)
                        .frame(width: 40, height: 40)
                        .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                        .shadow(color: .black.opacity(isLifted ? 0.35 : 0.25), radius: isLifted ? 10 : 5, y: isLifted ? 8 : 3)
                    Image(systemName: symbol)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                }
                Capsule()
                    .fill(color)
                    .frame(width: 3, height: 16)
            }
            .offset(y: -28 + (isLifted ? -16 : 0))
            .scaleEffect(isLifted ? 1.06 : 1, anchor: .bottom)
        }
    }
}
