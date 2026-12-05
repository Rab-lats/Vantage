import SwiftUI
import MapKit
import CoreImage
import CoreImage.CIFilterBuiltins
import PhotosUI
import UIKit

@MainActor
enum QRCodeGenerator {
    private static let context = CIContext()

    static func image(for payload: String, scale: CGFloat = 12) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(payload.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: scale, y: scale)),
              let cgImage = context.createCGImage(output, from: output.extent) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }
}

struct QRCodeImage: View {
    let payload: String

    var body: some View {
        if let image = QRCodeGenerator.image(for: payload) {
            Image(uiImage: image)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
        } else {
            Image(systemName: "qrcode")
                .resizable()
                .scaledToFit()
                .foregroundStyle(.black)
        }
    }
}

enum TravelMode {
    case driving
    case walking

    var appleKey: String {
        switch self {
        case .driving:
            return MKLaunchOptionsDirectionsModeDriving
        case .walking:
            return MKLaunchOptionsDirectionsModeWalking
        }
    }

    var googleKey: String {
        switch self {
        case .driving:
            return "driving"
        case .walking:
            return "walking"
        }
    }

    var title: String {
        switch self {
        case .driving:
            return "Driving directions"
        case .walking:
            return "Walking directions"
        }
    }
}

@MainActor
enum MapsLauncher {
    static func openAppleMaps(name: String, coordinate: CLLocationCoordinate2D, mode: TravelMode) {
        let destination = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        destination.name = name
        MKMapItem.openMaps(
            with: [MKMapItem.forCurrentLocation(), destination],
            launchOptions: [MKLaunchOptionsDirectionsModeKey: mode.appleKey]
        )
    }

    static func openGoogleMaps(coordinate: CLLocationCoordinate2D, mode: TravelMode) {
        let urlString = "https://www.google.com/maps/dir/?api=1&destination=\(coordinate.latitude),\(coordinate.longitude)&travelmode=\(mode.googleKey)"
        guard let url = URL(string: urlString) else { return }
        UIApplication.shared.open(url)
    }
}

struct NavigateTarget: Identifiable {
    let id = UUID()
    let name: String
    let coordinate: CLLocationCoordinate2D
    let mode: TravelMode
}

struct NavigateWithSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    let target: NavigateTarget

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Navigate With")
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(VColor.text)
                .padding(.top, 26)
            Text("Directions to \(target.name)")
                .font(.system(size: 13.5))
                .foregroundStyle(VColor.gray)
                .padding(.top, 4)
                .padding(.bottom, 12)

            option(
                icon: "map.fill",
                background: AnyShapeStyle(Color.black),
                title: "Apple Maps",
                subtitle: target.mode.title
            ) {
                MapsLauncher.openAppleMaps(name: target.name, coordinate: target.coordinate, mode: target.mode)
                finish("Apple Maps")
            }

            Rectangle().fill(VColor.hair).frame(height: 1)

            option(
                icon: "mappin.and.ellipse",
                background: AnyShapeStyle(LinearGradient(colors: [Color(hex: 0x4285F4), Color(hex: 0x34A853), Color(hex: 0xFBBC05), Color(hex: 0xEA4335)], startPoint: .topLeading, endPoint: .bottomTrailing)),
                title: "Google Maps",
                subtitle: target.mode.title
            ) {
                MapsLauncher.openGoogleMaps(coordinate: target.coordinate, mode: target.mode)
                finish("Google Maps")
            }

            Button("Cancel") {
                dismiss()
            }
            .buttonStyle(FilledActionStyle(fill: VColor.fill, foreground: VColor.text))
            .padding(.top, 16)
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 12)
        .presentationDetents([.height(330)])
        .presentationDragIndicator(.visible)
        .presentationBackground(.regularMaterial)
    }

    private func option(icon: String, background: AnyShapeStyle, title: String, subtitle: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(VColor.text)
                    Text(subtitle)
                        .font(.system(size: 12.5))
                        .foregroundStyle(VColor.gray)
                }
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(VColor.gray)
            }
            .padding(.vertical, 14)
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func finish(_ app: String) {
        dismiss()
        appState.showToast("Opening \(app) to \(target.name)", icon: "location.fill")
    }
}

struct PassDetailMapView: View {
    @Environment(AppState.self) private var appState
    let passID: UUID

    var body: some View {
        if let pass = appState.pass(id: passID), let event = appState.event(id: pass.eventId) {
            PassDetailContent(pass: pass, event: event)
        } else {
            ContentUnavailableView("Pass Not Found", systemImage: "ticket", description: Text("This pass may have been revoked by the organizer."))
        }
    }
}

private struct PassDetailContent: View {
    @Environment(AppState.self) private var appState
    @Environment(LocationManager.self) private var locationManager
    @Environment(\.dismiss) private var dismiss

    let pass: Pass
    let event: Event

    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var walkingRoute: MKRoute?
    @State private var navigateTarget: NavigateTarget?
    @State private var photoCategory: PhotoCategory = .gates
    @State private var photoItem: PhotosPickerItem?
    @State private var reviewTarget: ReviewTarget?
    @State private var reportPin: VenuePin?
    @State private var show3DGuide = false
    @State private var showAR = false

    private var parking: VenuePin? { appState.pin(id: pass.parkingPinId) }
    private var gate: VenuePin? { appState.pin(id: pass.gatePinId) }
    private var gateStatus: PinStatus {
        gate.map { appState.status(for: $0) } ?? .unknown
    }

    private var alternativeGate: VenuePin? {
        guard let gate, gateStatus.isBlocking else { return nil }
        let anchor = parking?.point.coordinate ?? gate.point.coordinate
        return appState.pins(for: event.id, kind: .gate)
            .filter { $0.id != gate.id && (appState.status(for: $0).level?.severity ?? 0) <= 1 }
            .min { Geo.haversineMeters($0.point.coordinate, anchor) < Geo.haversineMeters($1.point.coordinate, anchor) }
    }

    private var extraMetersToAlternative: Double? {
        guard let gate, let alternativeGate else { return nil }
        let anchor = parking?.point.coordinate ?? gate.point.coordinate
        return Geo.haversineMeters(alternativeGate.point.coordinate, anchor) - Geo.haversineMeters(gate.point.coordinate, anchor)
    }

    private var routeKey: String { "\(pass.parkingPinId?.uuidString ?? "-")|\(pass.gatePinId?.uuidString ?? "-")" }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    hero(topInset: proxy.safeAreaInsets.top)

                    qrCard
                        .padding(.horizontal, 20)
                        .padding(.top, -28)

                    VStack(spacing: 0) {
                        assignmentSection
                        wayfindingSection
                            .padding(.top, 26)
                        actionButtons
                            .padding(.top, 14)
                        SectionLabel("Pass Details")
                            .padding(.top, 28)
                            .padding(.bottom, 10)
                        infoGroup
                        VenuePhotoGallery(eventID: event.id, pass: pass)
                            .padding(.top, 28)
                        reviewsSection
                            .padding(.top, 28)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 24)
                    .padding(.bottom, 60)
                }
            }
            .scrollIndicators(.hidden)
            .ignoresSafeArea(edges: .top)
        }
        .background(VColor.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $navigateTarget) { target in
            NavigateWithSheet(target: target)
        }
        .sheet(item: $reviewTarget) { target in
            ReviewComposerSheet(target: target)
        }
        .sheet(item: $reportPin) { pin in
            StatusReportSheet(pin: pin)
        }
        .fullScreenCover(isPresented: $show3DGuide) {
            VenueGuideView(eventID: event.id, passID: pass.id)
                .toastHost()
        }
        .fullScreenCover(isPresented: $showAR) {
            ARSeatNavigatorView(passID: pass.id)
                .toastHost()
        }
        .task(id: routeKey) {
            await loadWalkingRoute()
        }
        .onChange(of: photoItem) { _, item in
            importPhoto(item)
        }
        .onAppear {
            if locationManager.isAuthorized {
                locationManager.requestPermission()
            }
        }
    }

    private func hero(topInset: CGFloat) -> some View {
        let shareImage = Image(uiImage: QRCodeGenerator.image(for: pass.passId) ?? UIImage())

        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                CircleIconButton(systemName: "chevron.left", onDark: true) {
                    dismiss()
                }
                Spacer()
                ShareLink(
                    item: shareImage,
                    subject: Text(event.name),
                    message: Text("Vantage pass \(pass.passId) · \(pass.seatLine)"),
                    preview: SharePreview(pass.passId, image: shareImage)
                ) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 38, height: 38)
                        .foregroundStyle(.white)
                        .background(Color.white.opacity(0.14), in: Circle())
                }
            }

            Text(event.issuer)
                .font(.system(size: 11, weight: .bold))
                .tracking(1.3)
                .opacity(0.7)
                .padding(.top, 28)

            Text(event.name)
                .font(.system(size: 30, weight: .heavy))
                .tracking(-0.6)
                .padding(.top, 4)
                .padding(.bottom, 2)

            Text(event.subtitle)
                .font(.system(size: 15))
                .opacity(0.85)

            Label(event.dateLine, systemImage: "calendar")
                .font(.system(size: 14.5, weight: .semibold))
                .opacity(0.94)
                .padding(.top, 18)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 22)
        .padding(.top, topInset + 8)
        .padding(.bottom, 54)
        .background {
            ZStack {
                pass.theme.gradient
                RadialGradient(colors: [.white.opacity(0.14), .clear], center: .topTrailing, startRadius: 0, endRadius: 320)
            }
        }
    }

    private var qrCard: some View {
        VStack(spacing: 10) {
            QRCodeImage(payload: pass.passId)
                .frame(width: 160, height: 160)
            Text("PASS ID · \(pass.passId.uppercased())")
                .font(.system(size: 12, weight: .semibold))
                .tracking(0.4)
                .foregroundStyle(Color(hex: 0x8E8E93))
            Text("\(pass.holderName) · \(pass.ticketType)")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Color(hex: 0x3A3A3F))
                .lineLimit(1)
        }
        .padding(22)
        .frame(maxWidth: .infinity)
        .background(.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.1), radius: 15, y: 10)
    }

    private var assignmentSection: some View {
        VStack(spacing: 10) {
            SectionLabel("Your Assignment")
            HStack(spacing: 10) {
                AssignmentTile(icon: PinKind.parking.systemImage, color: PinKind.parking.color, title: "Parking", value: parking?.name ?? "Not assigned")
                AssignmentTile(icon: PinKind.gate.systemImage, color: PinKind.gate.color, title: "Gate", value: gate?.name ?? "Not assigned")
            }
            AssignmentTile(icon: "chair.fill", color: VColor.accent2, title: "Seat / Section", value: pass.seatLine)
        }
    }

    private var wayfindingSection: some View {
        VStack(spacing: 12) {
            SectionLabel("Live Gate & Parking Status")

            if let gate, gateStatus.isBlocking {
                GateAdvisoryBanner(gate: gate, status: gateStatus, alternative: alternativeGate, extraMeters: extraMetersToAlternative) {
                    if let alternativeGate {
                        navigateTarget = NavigateTarget(name: alternativeGate.name, coordinate: alternativeGate.point.coordinate, mode: .walking)
                    }
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            LiveStatusPanel(pins: [parking, gate].compactMap { $0 }) { pin in
                reportPin = pin
            }

            SectionLabel("Wayfinding")
                .padding(.top, 14)

            Map(position: $cameraPosition) {
                UserAnnotation()

                Marker(event.venueName, systemImage: "star.fill", coordinate: event.location.coordinate)
                    .tint(VColor.accent)

                if let parking {
                    Annotation(parking.name, coordinate: parking.point.coordinate) {
                        PinBadge(kind: .parking)
                    }
                }

                if let gate {
                    Annotation(gate.name, coordinate: gate.point.coordinate) {
                        PinBadge(kind: .gate)
                    }
                }

                if let walkingRoute {
                    MapPolyline(walkingRoute.polyline)
                        .stroke(VColor.success, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                } else if let parking, let gate {
                    MapPolyline(coordinates: [parking.point.coordinate, gate.point.coordinate])
                        .stroke(VColor.success, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [6, 6]))
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .mapControls {
                MapUserLocationButton()
                MapCompass()
            }
            .frame(height: 290)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(VColor.hair, lineWidth: 1))

            VStack(spacing: 0) {
                DistanceRow(
                    icon: "location.fill",
                    color: VColor.accent,
                    title: "You → \(parking?.name ?? "Parking")",
                    value: userDistanceText(to: parking?.point.coordinate, driving: true)
                )
                Rectangle().fill(VColor.hair).frame(height: 1)
                DistanceRow(
                    icon: "figure.walk",
                    color: VColor.success,
                    title: "Parking → \(gate?.name ?? "Gate")",
                    value: parkingToGateText
                )
                Rectangle().fill(VColor.hair).frame(height: 1)
                DistanceRow(
                    icon: PinKind.gate.systemImage,
                    color: PinKind.gate.color,
                    title: "You → \(gate?.name ?? "Gate")",
                    value: userDistanceText(to: gate?.point.coordinate, driving: false)
                )
            }
            .vCard(radius: 18)

            if !locationManager.isAuthorized {
                Button {
                    locationManager.requestPermission()
                    if locationManager.authorization == .denied || locationManager.authorization == .restricted,
                       let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Label("Enable Location for Live Distance", systemImage: "location.circle.fill")
                }
                .buttonStyle(PillButtonStyle())
            }
        }
    }

    private var parkingToGateText: String {
        guard let parking, let gate else { return "Not assigned" }
        if let walkingRoute {
            return "\(Geo.formatDistance(walkingRoute.distance)) · \(max(1, Int((walkingRoute.expectedTravelTime / 60).rounded()))) min walk"
        }
        let meters = Geo.haversineMeters(parking.point.coordinate, gate.point.coordinate)
        return "\(Geo.formatDistance(meters)) · \(Geo.walkingMinutes(meters)) min walk"
    }

    private func userDistanceText(to coordinate: CLLocationCoordinate2D?, driving: Bool) -> String {
        guard let coordinate else { return "Not assigned" }
        guard let meters = locationManager.distance(to: coordinate) else {
            return locationManager.isAuthorized ? "Locating…" : "Location off"
        }
        let minutes = driving ? Geo.drivingMinutes(meters) : Geo.walkingMinutes(meters)
        return "\(Geo.formatDistance(meters)) · \(minutes) min \(driving ? "drive" : "walk")"
    }

    private var actionButtons: some View {
        VStack(spacing: 10) {
            Button {
                if let parking {
                    navigateTarget = NavigateTarget(name: parking.name, coordinate: parking.point.coordinate, mode: .driving)
                } else {
                    navigateTarget = NavigateTarget(name: event.venueName, coordinate: event.location.coordinate, mode: .driving)
                }
            } label: {
                Label(parking == nil ? "Directions to Venue" : "Directions to Parking", systemImage: "car.fill")
            }
            .buttonStyle(.vPrimary)

            Button {
                let destination = (alternativeGate ?? gate).map { ($0.name, $0.point.coordinate) } ?? (event.venueName, event.location.coordinate)
                navigateTarget = NavigateTarget(name: destination.0, coordinate: destination.1, mode: .walking)
            } label: {
                Label("Walk to \((alternativeGate ?? gate)?.name ?? event.venueName)", systemImage: "figure.walk")
            }
            .buttonStyle(.vSecondary)

            Button {
                show3DGuide = true
            } label: {
                Label(appState.blueprint(for: event.id) == nil ? "3D Seat Guide (not mapped yet)" : "3D Seat Guide", systemImage: "cube.transparent")
            }
            .buttonStyle(FilledActionStyle(fill: VColor.accent, foreground: .white))

            Button {
                showAR = true
            } label: {
                Label("AR Walk to My Seat", systemImage: "arkit")
            }
            .buttonStyle(FilledActionStyle(fill: VColor.success, foreground: .white))

            NavigationLink(value: AttendeeRoute.parking(pass.id)) {
                Label("Find Nearby Parking", systemImage: "parkingsign.circle.fill")
            }
            .buttonStyle(.vSecondary)
        }
    }

    private var infoGroup: some View {
        VStack(spacing: 0) {
            InfoRow(key: "Venue", value: event.venueName)
            InfoRow(key: "Address", value: event.address)
            InfoRow(key: "Section", value: pass.section)
            InfoRow(key: "Row", value: pass.row)
            InfoRow(key: "Seat", value: pass.seat)
            InfoRow(key: "Gate", value: gate?.name ?? "—")
            InfoRow(key: "Parking", value: parking?.name ?? "—")
            InfoRow(key: "Ticket Type", value: pass.ticketType)
            InfoRow(key: "Holder", value: pass.holderName, showsDivider: false)
        }
        .vCard(radius: 22)
    }

    private var photoGuide: some View {
        let photos = appState.photos(for: event.id, category: photoCategory)

        return VStack(alignment: .leading, spacing: 12) {
            SectionLabel("Community Photo Guide")

            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(PhotoCategory.allCases) { category in
                        let active = category == photoCategory
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                photoCategory = category
                            }
                        } label: {
                            Text(category.title)
                                .font(.system(size: 12.5, weight: .semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .foregroundStyle(active ? VColor.primaryButtonText : VColor.text)
                                .background(active ? VColor.primaryButton : VColor.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(active ? Color.clear : VColor.hair, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 2)
            }
            .scrollIndicators(.hidden)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Color.clear
                        .aspectRatio(1, contentMode: .fit)
                        .overlay {
                            VStack(spacing: 5) {
                                Image(systemName: "photo.badge.plus")
                                    .font(.system(size: 20))
                                Text("Add Photo")
                                    .font(.system(size: 10.5, weight: .semibold))
                            }
                            .foregroundStyle(VColor.gray)
                        }
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                                .foregroundStyle(VColor.grayLight)
                        )
                }
                .buttonStyle(PressableStyle(scale: 0.96))

                ForEach(photos) { photo in
                    if let image = appState.image(for: photo) {
                        Color.clear
                            .aspectRatio(1, contentMode: .fit)
                            .overlay {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFill()
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(VColor.hair, lineWidth: 1))
                    }
                }
            }

            if photos.isEmpty {
                EmptyHint("No \(photoCategory.title.lowercased()) photos yet — help other attendees by adding one.")
            }
        }
    }

    private var reviewsSection: some View {
        let reviews = appState.reviews(for: event.id.uuidString)

        return VStack(spacing: 10) {
            HStack {
                SectionLabel("Reviews")
                Button {
                    reviewTarget = ReviewTarget(id: event.id.uuidString, title: event.name)
                } label: {
                    Label("Write a Review", systemImage: "star.fill")
                }
                .buttonStyle(PillButtonStyle())
            }
            if reviews.isEmpty {
                EmptyHint("No reviews yet — be the first to share your experience.")
            } else {
                ForEach(reviews) { review in
                    ReviewCard(review: review)
                }
            }
        }
    }

    private func loadWalkingRoute() async {
        walkingRoute = nil
        guard let parking, let gate else { return }
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: parking.point.coordinate))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: gate.point.coordinate))
        request.transportType = .walking
        do {
            let response = try await MKDirections(request: request).calculate()
            walkingRoute = response.routes.first
        } catch {
            walkingRoute = nil
        }
    }

    private func importPhoto(_ item: PhotosPickerItem?) {
        guard let item else { return }
        let category = photoCategory
        let eventID = event.id
        Task {
            let data = try? await item.loadTransferable(type: Data.self)
            photoItem = nil
            if let data, appState.addPhoto(eventID: eventID, category: category, data: data) {
                appState.showToast("Photo added to \(category.title)", icon: "photo.fill")
            } else {
                appState.showToast("Couldn't add that photo", icon: "exclamationmark.triangle.fill")
            }
        }
    }
}

private struct AssignmentTile: View {
    let icon: String
    let color: Color
    let title: String
    let value: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(color, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title.uppercased())
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(0.7)
                    .foregroundStyle(VColor.gray)
                Text(value)
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(VColor.text)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .vCard(radius: 18)
    }
}

private struct DistanceRow: View {
    let icon: String
    let color: Color
    let title: String
    let value: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(color)
                .frame(width: 28, height: 28)
                .background(color.opacity(0.14), in: Circle())
            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(VColor.text)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(VColor.gray)
                .monospacedDigit()
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }
}

struct SeatLocatorView: View {
    @Environment(AppState.self) private var appState
    let passID: UUID

    @State private var progress: CGFloat = 0
    @State private var status = ""
    @State private var routeState: RouteState = .idle

    enum RouteState {
        case idle
        case routing
        case done
    }

    var body: some View {
        Group {
            if let pass = appState.pass(id: passID), let event = appState.event(id: pass.eventId) {
                content(pass: pass, event: event)
            } else {
                ContentUnavailableView("Pass Not Found", systemImage: "ticket")
            }
        }
        .background(VColor.background.ignoresSafeArea())
        .navigationTitle("Your Seat")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func content(pass: Pass, event: Event) -> some View {
        let gate = appState.pin(id: pass.gatePinId)
        let parking = appState.pin(id: pass.parkingPinId)
        let walk: Int = {
            guard let gate, let parking else { return 4 }
            return Geo.walkingMinutes(Geo.haversineMeters(parking.point.coordinate, gate.point.coordinate)) + 2
        }()
        let gateName = gate?.name ?? "your gate"

        return VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(event.venueName)
                        .font(.system(size: 26, weight: .heavy))
                        .tracking(-0.5)
                        .foregroundStyle(VColor.text)
                    Text(event.city)
                        .font(.system(size: 14))
                        .foregroundStyle(VColor.gray)
                        .padding(.top, 3)

                    HStack(spacing: 8) {
                        chip("Section", pass.section)
                        chip("Row", pass.row)
                        chip("Seat", pass.seat)
                    }
                    .padding(.top, 14)

                    VenueMapDrawing(
                        sections: event.sections,
                        highlighted: pass.section,
                        seatLabel: "SEAT \(pass.seat)",
                        gateLabel: gate?.name ?? "Entrance"
                    )
                    .padding(16)
                    .background(VColor.mapDark, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .shadow(color: .black.opacity(0.08), radius: 15, y: 10)
                    .padding(.top, 14)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 20)
            }
            .scrollIndicators(.hidden)

            VStack(spacing: 0) {
                Capsule()
                    .fill(Color(hex: 0xD0D0D5))
                    .frame(width: 36, height: 5)
                    .padding(.bottom, 14)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Seat \(pass.seat)")
                            .font(.system(size: 22, weight: .heavy))
                            .foregroundStyle(VColor.text)
                        Text("Section \(pass.section) · Row \(pass.row) · \(gateName)")
                            .font(.system(size: 13.5))
                            .foregroundStyle(VColor.gray)
                            .lineLimit(2)
                    }
                    Spacer()
                    VStack(spacing: 0) {
                        Text("\(walk)")
                            .font(.system(size: 18, weight: .heavy))
                            .foregroundStyle(VColor.text)
                        Text("MIN WALK")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(VColor.gray)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(VColor.fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(VColor.fill)
                        Capsule()
                            .fill(VColor.route)
                            .frame(width: geo.size.width * progress)
                    }
                }
                .frame(height: 6)
                .padding(.top, 16)

                Text(status.isEmpty ? " " : status)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(VColor.gray)
                    .padding(.top, 8)
                    .contentTransition(.opacity)

                Button {
                    startRoute(section: pass.section, gateName: gateName, walk: walk)
                } label: {
                    switch routeState {
                    case .idle:
                        Label("Start Route", systemImage: "location.north.line.fill")
                    case .routing:
                        Label("Routing…", systemImage: "hourglass")
                    case .done:
                        Label("Route Complete · Restart", systemImage: "checkmark")
                    }
                }
                .buttonStyle(.vPrimary)
                .disabled(routeState == .routing)
                .padding(.top, 12)
            }
            .padding(.horizontal, 22)
            .padding(.top, 14)
            .padding(.bottom, 14)
            .background {
                UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26, style: .continuous)
                    .fill(VColor.card)
                    .shadow(color: .black.opacity(0.08), radius: 15, y: -8)
                    .ignoresSafeArea(edges: .bottom)
            }
        }
    }

    private func chip(_ key: String, _ value: String) -> some View {
        HStack(spacing: 4) {
            Text(key)
                .foregroundStyle(VColor.text)
            Text(value)
                .foregroundStyle(VColor.accent)
        }
        .font(.system(size: 13, weight: .semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(.horizontal, 13)
        .padding(.vertical, 8)
        .background(VColor.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(VColor.hair, lineWidth: 1))
    }

    private func startRoute(section: String, gateName: String, walk: Int) {
        if routeState == .done {
            progress = 0
            status = ""
            routeState = .idle
            return
        }
        routeState = .routing
        status = "Calculating best path…"
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            withAnimation(.linear(duration: 2.4)) {
                progress = 1
            }
            status = "Heading to \(gateName) · \(walk) min walk"
            try? await Task.sleep(for: .milliseconds(2450))
            status = "Arrived near \(section) entrance"
            routeState = .done
            appState.showToast("You've arrived at your section", icon: "checkmark.circle.fill")
        }
    }
}

struct VenueMapDrawing: View {
    let sections: [String]
    let highlighted: String
    let seatLabel: String
    let gateLabel: String

    @State private var pulse = false

    struct Block: Identifiable {
        let id: Int
        let name: String
        let center: CGPoint
        let size: CGSize
        let isTarget: Bool
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let blocks = Self.layout(sections: sections, highlighted: highlighted, in: size)
            let target = blocks.first { $0.isTarget }
            let start = CGPoint(x: size.width / 2, y: size.height * 0.9)

            ZStack {
                Ellipse()
                    .fill(Color(hex: 0x232327))
                    .overlay(Ellipse().strokeBorder(Color(hex: 0x3A3A3F), lineWidth: 1.5))
                    .frame(width: size.width * 0.42, height: size.height * 0.16)
                    .position(x: size.width / 2, y: size.height * 0.12)

                Text("STAGE")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color(hex: 0x8E8E93))
                    .position(x: size.width / 2, y: size.height * 0.12)

                ForEach(blocks) { block in
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(block.isTarget ? VColor.accent.opacity(0.9) : Color(hex: 0x232327))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(block.isTarget ? Color.clear : Color(hex: 0x3A3A3F), lineWidth: 1)
                        )
                        .overlay(
                            Text(block.name)
                                .font(.system(size: 9.5, weight: block.isTarget ? .bold : .regular))
                                .foregroundStyle(block.isTarget ? Color.white : Color(hex: 0x8E8E93))
                                .multilineTextAlignment(.center)
                                .minimumScaleFactor(0.7)
                                .padding(4)
                        )
                        .frame(width: block.size.width, height: block.size.height)
                        .position(block.center)
                }

                if let target {
                    let end = CGPoint(x: target.center.x, y: target.center.y + target.size.height / 2)

                    TimelineView(.animation) { context in
                        let cycle = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.2) / 1.2
                        Path { path in
                            path.move(to: start)
                            path.addQuadCurve(to: end, control: CGPoint(x: end.x, y: start.y))
                        }
                        .stroke(VColor.success, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [8, 6], dashPhase: CGFloat(cycle) * -28))
                    }

                    Circle()
                        .fill(Color(hex: 0xFFD60A))
                        .frame(width: 8, height: 8)
                        .position(x: target.center.x, y: target.center.y - target.size.height / 2)

                    Text(seatLabel)
                        .font(.system(size: 8, weight: .heavy))
                        .foregroundStyle(Color(hex: 0xFFD60A))
                        .position(x: target.center.x, y: target.center.y - target.size.height / 2 - 10)
                }

                Text(gateLabel.uppercased())
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(Color(hex: 0xE5E5EA))
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color(hex: 0x1C1C1E)).overlay(Capsule().strokeBorder(Color(hex: 0x3A3A3F), lineWidth: 1)))
                    .position(x: size.width / 2, y: size.height * 0.8)

                Circle()
                    .fill(VColor.success)
                    .frame(width: 14, height: 14)
                    .scaleEffect(pulse ? 2.6 : 1)
                    .opacity(pulse ? 0 : 0.9)
                    .position(start)

                Circle()
                    .fill(VColor.success)
                    .frame(width: 14, height: 14)
                    .position(start)

                Text("YOU ARE HERE")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color(hex: 0xC7C7CC))
                    .position(x: size.width / 2, y: size.height * 0.97)
            }
        }
        .aspectRatio(320.0 / 290.0, contentMode: .fit)
        .onAppear {
            withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) {
                pulse = true
            }
        }
    }

    static func layout(sections: [String], highlighted: String, in size: CGSize) -> [Block] {
        guard !sections.isEmpty, size.width > 0, size.height > 0 else { return [] }
        let columns = sections.count == 1 ? 1 : 2
        let rows = Int((Double(sections.count) / Double(columns)).rounded(.up))
        let top = size.height * 0.26
        let bottom = size.height * 0.72
        let rowHeight = (bottom - top) / CGFloat(rows)
        let blockHeight = max(18, min(52, rowHeight - 10))
        let blockWidth = size.width * (columns == 1 ? 0.5 : 0.36)
        return sections.enumerated().map { index, name in
            let row = index / columns
            let column = index % columns
            let x: CGFloat
            if columns == 1 {
                x = size.width / 2
            } else {
                x = column == 0 ? size.width * 0.24 : size.width * 0.76
            }
            let y = top + rowHeight * (CGFloat(row) + 0.5)
            return Block(
                id: index,
                name: name,
                center: CGPoint(x: x, y: y),
                size: CGSize(width: blockWidth, height: blockHeight),
                isTarget: name.caseInsensitiveCompare(highlighted) == .orderedSame
            )
        }
    }
}

struct ParkingFinderView: View {
    @Environment(AppState.self) private var appState
    @Environment(LocationManager.self) private var locationManager
    let passID: UUID

    @State private var selectedID: UUID?
    @State private var navigateTarget: NavigateTarget?
    @State private var cameraPosition: MapCameraPosition = .automatic

    var body: some View {
        Group {
            if let pass = appState.pass(id: passID), let event = appState.event(id: pass.eventId) {
                content(pass: pass, event: event)
            } else {
                ContentUnavailableView("Pass Not Found", systemImage: "ticket")
            }
        }
        .background(VColor.background.ignoresSafeArea())
        .navigationTitle("Find Parking")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $navigateTarget) { target in
            NavigateWithSheet(target: target)
        }
    }

    private func content(pass: Pass, event: Event) -> some View {
        let gate = appState.pin(id: pass.gatePinId)
        let anchor = gate?.point.coordinate ?? event.location.coordinate
        let lots = appState.pins(for: event.id, kind: .parking).sorted { first, second in
            let firstBlocked = appState.status(for: first).isBlocking
            let secondBlocked = appState.status(for: second).isBlocking
            if firstBlocked != secondBlocked {
                return !firstBlocked
            }
            return Geo.haversineMeters(first.point.coordinate, anchor) < Geo.haversineMeters(second.point.coordinate, anchor)
        }

        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Map(position: $cameraPosition) {
                    UserAnnotation()
                    if let gate {
                        Annotation(gate.name, coordinate: gate.point.coordinate) {
                            PinBadge(kind: .gate)
                        }
                    } else {
                        Marker(event.venueName, systemImage: "star.fill", coordinate: event.location.coordinate)
                            .tint(VColor.accent)
                    }
                    ForEach(Array(lots.enumerated()), id: \.element.id) { index, lot in
                        Annotation(lot.name, coordinate: lot.point.coordinate) {
                            PinBadge(kind: .parking, label: letter(index))
                                .scaleEffect(selectedID == lot.id ? 1.25 : 1)
                                .animation(.spring(response: 0.3, dampingFraction: 0.6), value: selectedID)
                        }
                    }
                }
                .mapStyle(.standard(pointsOfInterest: .excludingAll))
                .mapControls {
                    MapUserLocationButton()
                }
                .frame(height: 230)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(VColor.hair, lineWidth: 1))

                Label("Full or closed lots drop to the bottom · then sorted by walk to \(gate?.name ?? event.venueName)", systemImage: "arrow.up.arrow.down")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(VColor.gray)
                    .padding(.horizontal, 4)

                if lots.isEmpty {
                    EmptyHint("The organizer hasn't pinned any parking for this event yet.")
                } else {
                    ForEach(Array(lots.enumerated()), id: \.element.id) { index, lot in
                        lotCard(index: index, lot: lot, anchor: anchor, gateName: gate?.name ?? event.venueName, assignedID: pass.parkingPinId)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 60)
        }
        .scrollIndicators(.hidden)
    }

    private func lotCard(index: Int, lot: VenuePin, anchor: CLLocationCoordinate2D, gateName: String, assignedID: UUID?) -> some View {
        let toGate = Geo.haversineMeters(lot.point.coordinate, anchor)
        let selected = selectedID == lot.id
        let color = VColor.lotColors[index % VColor.lotColors.count]

        return Button {
            selectedID = lot.id
            withAnimation(.easeInOut(duration: 0.5)) {
                cameraPosition = .region(MKCoordinateRegion(center: lot.point.coordinate, latitudinalMeters: 500, longitudinalMeters: 500))
            }
            navigateTarget = NavigateTarget(name: lot.name, coordinate: lot.point.coordinate, mode: .driving)
        } label: {
            HStack(spacing: 14) {
                Text(letter(index))
                    .font(.system(size: 15, weight: .heavy))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(color, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(lot.name)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(VColor.text)
                            .lineLimit(1)
                        if lot.id == assignedID {
                            Text("ASSIGNED")
                                .font(.system(size: 9.5, weight: .heavy))
                                .foregroundStyle(VColor.accent)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(VColor.accent.opacity(0.14), in: Capsule())
                        }
                    }
                    HStack(spacing: 4) {
                        Circle()
                            .fill(VColor.success)
                            .frame(width: 7, height: 7)
                        Text("\(Geo.formatDistance(toGate)) to \(gateName) · \(Geo.walkingMinutes(toGate)) min walk")
                            .lineLimit(1)
                    }
                    .font(.system(size: 12.5))
                    .foregroundStyle(VColor.gray)
                    if let fromUser = locationManager.distance(to: lot.point.coordinate) {
                        Text("\(Geo.formatDistance(fromUser)) from you")
                            .font(.system(size: 12))
                            .foregroundStyle(VColor.gray)
                    }
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 6) {
                    StatusBadge(status: appState.status(for: lot), kind: .parking)
                    Text("Free")
                        .font(.system(size: 15, weight: .heavy))
                        .foregroundStyle(VColor.text)
                }
            }
            .padding(14)
            .background(selected ? VColor.accent.opacity(0.08) : VColor.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(selected ? VColor.accent : VColor.hair, lineWidth: 1.5))
        }
        .buttonStyle(PressableStyle(scale: 0.98))
    }

    private func letter(_ index: Int) -> String {
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        return String(letters[index % letters.count])
    }
}
