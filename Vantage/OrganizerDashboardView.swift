import SwiftUI
import MapKit

enum OrganizerTab: Hashable {
    case events
    case pins
    case passes
}

struct PassSheetItem: Identifiable {
    let id: UUID
}

struct OrganizerDashboardView: View {
    @State private var tab: OrganizerTab = .events

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack {
                OrganizerEventsView()
            }
            .tabItem { Label("Events", systemImage: "calendar") }
            .tag(OrganizerTab.events)

            NavigationStack {
                OrganizerPinsView()
            }
            .tabItem { Label("Pins", systemImage: "mappin.and.ellipse") }
            .tag(OrganizerTab.pins)

            NavigationStack {
                OrganizerPassesView()
            }
            .tabItem { Label("Passes", systemImage: "qrcode") }
            .tag(OrganizerTab.passes)
        }
        .tint(VColor.accent)
    }
}

struct OrganizerAccountMenu: View {
    @Environment(AppState.self) private var appState
    @State private var confirmReset = false

    var body: some View {
        Menu {
            Section(appState.currentUser?.email ?? "Organizer") {
                Button {
                    appState.toggleDarkMode()
                } label: {
                    Label(appState.isDarkMode ? "Light Mode" : "Dark Mode", systemImage: appState.isDarkMode ? "sun.max" : "moon")
                }
                Button {
                    confirmReset = true
                } label: {
                    Label("Seed Demo Data", systemImage: "arrow.counterclockwise")
                }
                Button(role: .destructive) {
                    appState.signOut()
                } label: {
                    Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right")
                }
            }
        } label: {
            AvatarView(initial: appState.currentUser?.initial ?? "O", size: 32)
        }
        .alert("Seed demo data to Firestore?", isPresented: $confirmReset) {
            Button("Reset", role: .destructive) {
                appState.resetDemoData()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes all events, pins, passes and reviews in Firestore and writes the demo event for every user.")
        }
    }
}

struct OrganizerEventsView: View {
    @Environment(AppState.self) private var appState
    @State private var showCreate = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    StatTile(icon: "calendar", value: appState.events.count, label: "Events", color: VColor.accent)
                    StatTile(icon: "mappin.and.ellipse", value: appState.pins.count, label: "Pins", color: PinKind.gate.color)
                    StatTile(icon: "qrcode", value: appState.passes.count, label: "Passes", color: VColor.accent2)
                }

                SectionLabel("Your Events")
                    .padding(.top, 24)
                    .padding(.bottom, 10)

                if appState.events.isEmpty {
                    EmptyHint("No events yet. Create one to start dropping pins and issuing passes.")
                        .vCard(radius: 20)
                } else {
                    VStack(spacing: 12) {
                        ForEach(appState.sortedEvents) { event in
                            NavigationLink(value: event.id) {
                                OrganizerEventCard(event: event)
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                }

                Button {
                    showCreate = true
                } label: {
                    Label("Create Event", systemImage: "plus")
                }
                .buttonStyle(.vPrimary)
                .padding(.top, 18)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .scrollIndicators(.hidden)
        .background(VColor.background.ignoresSafeArea())
        .navigationTitle("Organizer")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    showCreate = true
                } label: {
                    Image(systemName: "plus")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                OrganizerAccountMenu()
            }
        }
        .navigationDestination(for: UUID.self) { eventID in
            EventManageView(eventID: eventID)
        }
        .sheet(isPresented: $showCreate) {
            EventEditorView(existing: nil)
        }
    }
}

struct StatTile: View {
    let icon: String
    let value: Int
    let label: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(color)
                .frame(width: 30, height: 30)
                .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            Text("\(value)")
                .font(.system(size: 22, weight: .heavy))
                .foregroundStyle(VColor.text)
                .contentTransition(.numericText())
            Text(label.uppercased())
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(VColor.gray)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .vCard(radius: 18)
    }
}

struct OrganizerEventCard: View {
    @Environment(AppState.self) private var appState
    let event: Event

    var body: some View {
        let parkingCount = appState.pins(for: event.id, kind: .parking).count
        let gateCount = appState.pins(for: event.id, kind: .gate).count
        let passCount = appState.passes(for: event.id).count

        HStack(spacing: 14) {
            Text(String(event.name.prefix(1)).uppercased())
                .font(.system(size: 22, weight: .heavy))
                .foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .background(event.theme.gradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(event.name)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(VColor.text)
                    .lineLimit(1)
                Text(event.dateLine)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(VColor.gray)
                Text(event.venueName)
                    .font(.system(size: 12.5))
                    .foregroundStyle(VColor.gray)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    CountChip(icon: PinKind.parking.systemImage, value: parkingCount, color: PinKind.parking.color)
                    CountChip(icon: PinKind.gate.systemImage, value: gateCount, color: PinKind.gate.color)
                    CountChip(icon: "qrcode", value: passCount, color: VColor.accent2)
                }
                .padding(.top, 4)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(VColor.grayLight)
        }
        .padding(14)
        .vCard(radius: 20)
    }
}

struct CountChip: View {
    let icon: String
    let value: Int
    let color: Color

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
            Text("\(value)")
        }
        .font(.system(size: 11, weight: .bold))
        .foregroundStyle(color)
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(color.opacity(0.12), in: Capsule())
    }
}

struct PinRow: View {
    let pin: VenuePin
    var onDelete: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            PinBadge(kind: pin.kind, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(pin.name)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(VColor.text)
                    .lineLimit(1)
                Text(pin.address.isEmpty ? pin.point.formatted : pin.address)
                    .font(.system(size: 12))
                    .foregroundStyle(VColor.gray)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            Text(pin.kind.title.uppercased())
                .font(.system(size: 10, weight: .heavy))
                .foregroundStyle(pin.kind.color)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(pin.kind.color.opacity(0.12), in: Capsule())
            if let onDelete {
                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.red)
                        .frame(width: 30, height: 30)
                        .background(Color.red.opacity(0.1), in: Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .vCard(radius: 16)
    }
}

struct OrganizerPassRow: View {
    let pass: Pass

    var body: some View {
        HStack(spacing: 12) {
            QRCodeImage(payload: pass.passId)
                .padding(5)
                .frame(width: 50, height: 50)
                .background(.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(VColor.hair, lineWidth: 1))
            VStack(alignment: .leading, spacing: 2) {
                Text(pass.holderName)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(VColor.text)
                    .lineLimit(1)
                Text(pass.passId)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(VColor.accent)
                Text(pass.seatLine)
                    .font(.system(size: 12))
                    .foregroundStyle(VColor.gray)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 6) {
                Text(pass.inWallet ? "SCANNED" : "ISSUED")
                    .font(.system(size: 9.5, weight: .heavy))
                    .tracking(0.5)
                    .foregroundStyle(pass.inWallet ? VColor.success : VColor.gray)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background((pass.inWallet ? VColor.success : VColor.gray).opacity(0.14), in: Capsule())
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(VColor.grayLight)
            }
        }
        .padding(12)
        .vCard(radius: 18)
    }
}

struct EventManageView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    let eventID: UUID

    @State private var showEditor = false
    @State private var showPinPicker = false
    @State private var showAssign = false
    @State private var sheetPass: PassSheetItem?
    @State private var confirmDelete = false
    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var reportPin: VenuePin?
    @State private var showBulk = false
    @State private var showExport = false
    @State private var showVenueBuilder = false

    var body: some View {
        Group {
            if let event = appState.event(id: eventID) {
                content(event)
            } else {
                ContentUnavailableView("Event Removed", systemImage: "calendar.badge.minus")
            }
        }
        .background(VColor.background.ignoresSafeArea())
        .navigationTitle("Manage Event")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        showEditor = true
                    } label: {
                        Label("Edit Event", systemImage: "pencil")
                    }
                    Button {
                        showPinPicker = true
                    } label: {
                        Label("Drop Pins", systemImage: "mappin.and.ellipse")
                    }
                    Button {
                        showAssign = true
                    } label: {
                        Label("Assign Pass", systemImage: "qrcode")
                    }
                    Button {
                        showBulk = true
                    } label: {
                        Label("Bulk Import / Auto-Generate", systemImage: "tablecells")
                    }
                    Button {
                        Task {
                            await appState.saveDemoTemplate(eventID: eventID)
                        }
                    } label: {
                        Label("Use as Demo Default", systemImage: "pin.fill")
                    }
                    Button {
                        showExport = true
                    } label: {
                        Label("Export Passes", systemImage: "square.and.arrow.up")
                    }
                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Label("Delete Event", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $showEditor) {
            if let event = appState.event(id: eventID) {
                EventEditorView(existing: event)
            }
        }
        .sheet(isPresented: $showPinPicker) {
            if let event = appState.event(id: eventID) {
                MapPinPickerView(mode: .venuePins(eventID: event.id), initialCoordinate: event.location.coordinate)
            }
        }
        .sheet(isPresented: $showAssign) {
            AssignPassView(preselectedEventID: eventID)
        }
        .sheet(item: $sheetPass) { item in
            PassQRSheet(passID: item.id)
        }
        .sheet(item: $reportPin) { pin in
            StatusReportSheet(pin: pin)
        }
        .sheet(isPresented: $showBulk) {
            BulkPassesView(eventID: eventID)
        }
        .sheet(isPresented: $showExport) {
            PassExportView(eventID: eventID)
        }
        .fullScreenCover(isPresented: $showVenueBuilder) {
            VenueBuilderView(eventID: eventID)
        }
        .alert("Delete this event?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                appState.deleteEvent(id: eventID)
                appState.showToast("Event deleted", icon: "trash.fill")
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("All pins and passes for this event will also be removed.")
        }
    }

    private func content(_ event: Event) -> some View {
        let eventPins = appState.pins(for: event.id)
        let eventPasses = appState.passes(for: event.id)

        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(event.issuer)
                        .font(.system(size: 10.5, weight: .bold))
                        .tracking(1.1)
                        .opacity(0.65)
                    Text(event.name)
                        .font(.system(size: 26, weight: .heavy))
                        .tracking(-0.5)
                    Text(event.subtitle)
                        .font(.system(size: 14))
                        .opacity(0.85)
                    Label(event.dateLine, systemImage: "calendar")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.top, 10)
                    Label("\(event.venueName) · \(event.address)", systemImage: "mappin.and.ellipse")
                        .font(.system(size: 12.5))
                        .opacity(0.85)
                        .lineLimit(2)
                }
                .foregroundStyle(.white)
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(event.theme.gradient)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))

                Map(position: $cameraPosition) {
                    Marker(event.venueName, systemImage: "star.fill", coordinate: event.location.coordinate)
                        .tint(VColor.accent)
                    ForEach(eventPins) { pin in
                        Annotation(pin.name, coordinate: pin.point.coordinate) {
                            PinBadge(kind: pin.kind, size: 28)
                        }
                    }
                }
                .mapStyle(.standard(pointsOfInterest: .excludingAll))
                .id(eventPins.map(\.id))
                .frame(height: 230)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(VColor.hair, lineWidth: 1))
                .padding(.top, 16)

                Button {
                    showVenueBuilder = true
                } label: {
                    Label(appState.blueprint(for: event.id) == nil ? "Build 3D Venue Map" : "Edit 3D Venue Map", systemImage: "cube.transparent")
                }
                .buttonStyle(FilledActionStyle(fill: VColor.accent, foreground: .white))
                .padding(.top, 14)

                HStack {
                    SectionLabel("Venue Pins · \(eventPins.count)")
                    Button {
                        showPinPicker = true
                    } label: {
                        Label("Drop Pins", systemImage: "plus")
                    }
                    .buttonStyle(PillButtonStyle())
                }
                .padding(.top, 24)
                .padding(.bottom, 10)

                if eventPins.isEmpty {
                    EmptyHint("No pins yet. Drop Parking and Gate pins so attendees get gate-aware directions.")
                        .vCard(radius: 18)
                } else {
                    VStack(spacing: 8) {
                        ForEach(eventPins) { pin in
                            PinRow(pin: pin) {
                                appState.deletePin(id: pin.id)
                                appState.showToast("Removed \(pin.name)", icon: "trash.fill")
                            }
                        }
                    }
                }

                if !appState.pins(for: event.id, kind: .gate).isEmpty {
                    GatePosterButton(event: event, gates: appState.pins(for: event.id, kind: .gate))
                        .padding(.top, 10)
                }

                if !eventPins.isEmpty {
                    SectionLabel("Live Status · Official Override")
                        .padding(.top, 24)
                        .padding(.bottom, 10)
                    LiveStatusPanel(pins: eventPins, actionTitle: "Set") { pin in
                        reportPin = pin
                    }
                }

                VenuePhotoGallery(eventID: event.id, pass: nil, title: "Venue Photos & 360° Views")
                    .padding(.top, 24)

                SectionLabel("Seating Sections / Blocks")
                    .padding(.top, 24)
                    .padding(.bottom, 10)

                FlowLayout(spacing: 8) {
                    ForEach(event.sections, id: \.self) { section in
                        Text(section)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(VColor.text)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 8)
                            .background(VColor.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(VColor.hair, lineWidth: 1))
                    }
                }

                HStack {
                    SectionLabel("Passes · \(eventPasses.count)")
                    Button {
                        showAssign = true
                    } label: {
                        Label("Assign", systemImage: "qrcode")
                    }
                    .buttonStyle(PillButtonStyle())
                }
                .padding(.top, 24)
                .padding(.bottom, 10)

                if eventPasses.isEmpty {
                    EmptyHint("No passes issued yet.")
                        .vCard(radius: 18)
                } else {
                    VStack(spacing: 8) {
                        ForEach(eventPasses) { pass in
                            Button {
                                sheetPass = PassSheetItem(id: pass.id)
                            } label: {
                                OrganizerPassRow(pass: pass)
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                }

                Button {
                    showBulk = true
                } label: {
                    Label("Bulk Import CSV / Auto-Generate", systemImage: "tablecells.badge.ellipsis")
                }
                .buttonStyle(.vPrimary)
                .padding(.top, 18)

                HStack(spacing: 10) {
                    Button {
                        showAssign = true
                    } label: {
                        Label("Single Pass", systemImage: "qrcode")
                    }
                    .buttonStyle(.vSecondary)

                    Button {
                        showExport = true
                    } label: {
                        Label("Export", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.vSecondary)
                    .disabled(eventPasses.isEmpty)
                }
                .padding(.top, 10)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
    }
}

struct EventEditorView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    let existing: Event?

    @State private var name: String
    @State private var subtitle: String
    @State private var issuer: String
    @State private var date: Date
    @State private var venueName: String
    @State private var address: String
    @State private var city: String
    @State private var location: GeoPoint
    @State private var locationConfirmed: Bool
    @State private var sections: [String]
    @State private var newSection = ""
    @State private var theme: PassTheme
    @State private var showLocationPicker = false

    init(existing: Event?) {
        self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
        _subtitle = State(initialValue: existing?.subtitle ?? "")
        _issuer = State(initialValue: existing?.issuer ?? "THAPAR MOVIE CLUB · TMC")
        _date = State(initialValue: existing?.date ?? (Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date()))
        _venueName = State(initialValue: existing?.venueName ?? "")
        _address = State(initialValue: existing?.address ?? "")
        _city = State(initialValue: existing?.city ?? "Thapar Institute, Patiala")
        _location = State(initialValue: existing?.location ?? DemoData.defaultVenue)
        _locationConfirmed = State(initialValue: existing != nil)
        _sections = State(initialValue: existing?.sections ?? ["Block A", "Block B"])
        _theme = State(initialValue: existing?.theme ?? .cosmic)
    }

    private var canSave: Bool {
        !name.trimmed.isEmpty && !venueName.trimmed.isEmpty && !sections.isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Event") {
                    TextField("Event name", text: $name)
                    TextField("Tagline (e.g. Open Air Screening)", text: $subtitle)
                    TextField("Organiser / Issuer", text: $issuer)
                        .textInputAutocapitalization(.characters)
                    DatePicker("Date & Time", selection: $date)
                }

                Section("Venue") {
                    TextField("Venue name", text: $venueName)
                    TextField("Address", text: $address, axis: .vertical)
                    TextField("City / Campus", text: $city)
                    Button {
                        showLocationPicker = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "mappin.circle.fill")
                                .font(.system(size: 22))
                                .foregroundStyle(VColor.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Base Venue Location")
                                    .foregroundStyle(VColor.text)
                                Text(locationConfirmed ? location.formatted : "Not pinned yet — tap to drop pin")
                                    .font(.system(size: 12))
                                    .monospacedDigit()
                                    .foregroundStyle(VColor.gray)
                            }
                            Spacer()
                            Text(locationConfirmed ? "Change" : "Set on Map")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(VColor.accent)
                        }
                    }
                }

                Section {
                    ForEach(sections, id: \.self) { section in
                        Text(section)
                    }
                    .onDelete { offsets in
                        sections.remove(atOffsets: offsets)
                    }
                    .onMove { source, destination in
                        sections.move(fromOffsets: source, toOffset: destination)
                    }
                    HStack {
                        TextField("Add section / block", text: $newSection)
                            .onSubmit(addSection)
                        Button(action: addSection) {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 22))
                                .foregroundStyle(VColor.accent)
                        }
                        .buttonStyle(.plain)
                        .disabled(newSection.trimmed.isEmpty)
                    }
                } header: {
                    Text("Seating Sections / Blocks")
                } footer: {
                    Text("Attendee passes are assigned to one of these sections. Swipe to delete.")
                }

                Section("Pass Style") {
                    Picker("Theme", selection: $theme) {
                        ForEach(PassTheme.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(issuer.isEmpty ? "EVENT PASS" : issuer.uppercased())
                            .font(.system(size: 10, weight: .bold))
                            .tracking(1.1)
                            .opacity(0.65)
                        Text(name.isEmpty ? "Event Preview" : name)
                            .font(.system(size: 20, weight: .heavy))
                        Text(DateText.format(date, "dd MMM yyyy · h:mm a").uppercased())
                            .font(.system(size: 12, weight: .semibold))
                            .opacity(0.85)
                    }
                    .foregroundStyle(.white)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.gradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                }
            }
            .navigationTitle(existing == nil ? "New Event" : "Edit Event")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                }
            }
            .sheet(isPresented: $showLocationPicker) {
                MapPinPickerView(mode: .location, initialCoordinate: location.coordinate) { draft in
                    location = GeoPoint(draft.coordinate)
                    locationConfirmed = true
                    if address.trimmed.isEmpty {
                        address = draft.address
                    }
                    if venueName.trimmed.isEmpty {
                        venueName = draft.name
                    }
                }
            }
        }
        .toastHost()
    }

    private func addSection() {
        let value = newSection.trimmed
        guard !value.isEmpty else { return }
        guard !sections.contains(where: { $0.caseInsensitiveCompare(value) == .orderedSame }) else {
            appState.showToast("\(value) already exists", icon: "exclamationmark.circle.fill")
            return
        }
        sections.append(value)
        newSection = ""
    }

    private func save() {
        let event = Event(
            id: existing?.id ?? UUID(),
            name: name.trimmed,
            subtitle: subtitle.trimmed.isEmpty ? "Live Event" : subtitle.trimmed,
            issuer: issuer.trimmed.isEmpty ? "VANTAGE EVENTS" : issuer.trimmed.uppercased(),
            date: date,
            venueName: venueName.trimmed,
            address: address.trimmed,
            city: city.trimmed,
            location: location,
            sections: sections,
            theme: theme
        )
        appState.upsertEvent(event)
        appState.showToast(existing == nil ? "Event created" : "Event updated", icon: "calendar.badge.checkmark")
        dismiss()
    }
}

struct AssignPassView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var eventID: UUID?
    @State private var holderName = ""
    @State private var ticketType = "General Admission"
    @State private var section = ""
    @State private var row = ""
    @State private var seat = ""
    @State private var parkingID: UUID?
    @State private var gateID: UUID?
    @State private var theme: PassTheme = .cosmic
    @State private var createdPassID: UUID?

    init(preselectedEventID: UUID?) {
        _eventID = State(initialValue: preselectedEventID)
    }

    private var selectedEvent: Event? {
        guard let eventID else { return nil }
        return appState.event(id: eventID)
    }

    private var canGenerate: Bool {
        selectedEvent != nil && !holderName.trimmed.isEmpty && !section.isEmpty && !row.trimmed.isEmpty && !seat.trimmed.isEmpty
    }

    var body: some View {
        NavigationStack {
            Group {
                if let createdPassID, let pass = appState.pass(id: createdPassID) {
                    ScrollView {
                        VStack(spacing: 14) {
                            PassQRCard(pass: pass)
                            Button {
                                withAnimation {
                                    holderName = ""
                                    row = ""
                                    seat = ""
                                    self.createdPassID = nil
                                }
                            } label: {
                                Label("Assign Another Pass", systemImage: "plus")
                            }
                            .buttonStyle(.vSecondary)
                        }
                        .padding(20)
                    }
                    .background(VColor.background.ignoresSafeArea())
                } else if appState.events.isEmpty {
                    ContentUnavailableView("Create an Event First", systemImage: "calendar.badge.plus", description: Text("Passes are tied to an event, its sections and its pins."))
                } else {
                    form
                }
            }
            .navigationTitle(createdPassID == nil ? "Assign Pass" : "Pass Created")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(createdPassID == nil ? "Cancel" : "Close") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(createdPassID == nil ? "Generate" : "Done") {
                        if createdPassID == nil {
                            generate()
                        } else {
                            dismiss()
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(createdPassID == nil && !canGenerate)
                }
            }
        }
        .onAppear(perform: bootstrap)
        .onChange(of: eventID) { _, _ in
            applyEventDefaults()
        }
        .toastHost()
    }

    private var form: some View {
        let lots = eventID.map { appState.pins(for: $0, kind: .parking) } ?? []
        let gates = eventID.map { appState.pins(for: $0, kind: .gate) } ?? []

        return Form {
            Section("Event") {
                Picker("Event", selection: $eventID) {
                    ForEach(appState.sortedEvents) { event in
                        Text(event.name).tag(Optional(event.id))
                    }
                }
                if let event = selectedEvent {
                    LabeledContent("Venue", value: event.venueName)
                    LabeledContent("When", value: event.dateLine)
                }
            }

            Section("Attendee") {
                TextField("Attendee name", text: $holderName)
                    .textContentType(.name)
                TextField("Ticket type", text: $ticketType)
            }

            Section("Seat / Section") {
                Picker("Section", selection: $section) {
                    ForEach(selectedEvent?.sections ?? [], id: \.self) { item in
                        Text(item).tag(item)
                    }
                }
                TextField("Row", text: $row)
                    .textInputAutocapitalization(.characters)
                TextField("Seat", text: $seat)
                    .keyboardType(.numbersAndPunctuation)
            }

            Section {
                Picker(selection: $parkingID) {
                    Text("None").tag(UUID?.none)
                    ForEach(lots) { lot in
                        Text(lot.name).tag(Optional(lot.id))
                    }
                } label: {
                    Label("Parking", systemImage: PinKind.parking.systemImage)
                        .foregroundStyle(VColor.text)
                }
                Picker(selection: $gateID) {
                    Text("None").tag(UUID?.none)
                    ForEach(gates) { gate in
                        Text(gate.name).tag(Optional(gate.id))
                    }
                } label: {
                    Label("Gate", systemImage: PinKind.gate.systemImage)
                        .foregroundStyle(VColor.text)
                }
            } header: {
                Text("Wayfinding Assignment")
            } footer: {
                if lots.isEmpty || gates.isEmpty {
                    Text("Drop Parking and Gate pins for this event first (Event → Drop Pins) so the attendee gets gate-aware directions.")
                } else {
                    Text("The attendee sees these pins on their pass map with live distance and Apple Maps directions.")
                }
            }

            Section("Pass Style") {
                Picker("Theme", selection: $theme) {
                    ForEach(PassTheme.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section {
                Button(action: generate) {
                    Label("Generate Pass & QR", systemImage: "qrcode")
                        .font(.system(size: 15.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .disabled(!canGenerate)
            }
        }
    }

    private func bootstrap() {
        if eventID == nil {
            eventID = appState.sortedEvents.first?.id
        }
        applyEventDefaults()
    }

    private func applyEventDefaults() {
        guard let event = selectedEvent else { return }
        if !event.sections.contains(section) {
            section = event.sections.first ?? ""
        }
        let lots = appState.pins(for: event.id, kind: .parking)
        let gates = appState.pins(for: event.id, kind: .gate)
        if !lots.contains(where: { $0.id == parkingID }) {
            parkingID = lots.first?.id
        }
        if !gates.contains(where: { $0.id == gateID }) {
            gateID = gates.first?.id
        }
        theme = event.theme
    }

    private func generate() {
        guard canGenerate, let eventID else { return }
        let pass = appState.createPass(
            eventID: eventID,
            holderName: holderName.trimmed,
            section: section,
            row: row.trimmed.uppercased(),
            seat: seat.trimmed,
            ticketType: ticketType.trimmed.isEmpty ? "General Admission" : ticketType.trimmed,
            parkingPinID: parkingID,
            gatePinID: gateID,
            theme: theme
        )
        withAnimation {
            createdPassID = pass.id
        }
        appState.showToast("Pass \(pass.passId) generated", icon: "qrcode")
    }
}

struct PassQRCard: View {
    @Environment(AppState.self) private var appState
    let pass: Pass

    var body: some View {
        let event = appState.event(id: pass.eventId)
        let parking = appState.pin(id: pass.parkingPinId)
        let gate = appState.pin(id: pass.gatePinId)
        let qr = QRCodeGenerator.image(for: pass.passId) ?? UIImage()
        let qrImage = Image(uiImage: qr)

        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(event?.issuer ?? "EVENT PASS")
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(1.1)
                    .opacity(0.65)
                Text(event?.name ?? "Event")
                    .font(.system(size: 22, weight: .heavy))
                Text(event?.dateLine ?? "")
                    .font(.system(size: 13, weight: .semibold))
                    .opacity(0.85)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
            .background(pass.theme.gradient)

            VStack(spacing: 14) {
                qrImage
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 220, height: 220)
                    .padding(.top, 6)

                VStack(spacing: 3) {
                    Text(pass.passId)
                        .font(.system(size: 16, weight: .bold, design: .monospaced))
                        .foregroundStyle(.black)
                    Text(pass.holderName)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color(hex: 0x3A3A3F))
                }

                VStack(spacing: 0) {
                    cardRow("Section", pass.section)
                    cardRow("Row · Seat", "\(pass.row) · \(pass.seat)")
                    cardRow("Parking", parking?.name ?? "—")
                    cardRow("Gate", gate?.name ?? "—")
                    cardRow("Ticket", pass.ticketType, last: true)
                }
                .background(Color(hex: 0xF5F5F7), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                ShareLink(
                    item: qrImage,
                    subject: Text("Vantage Pass · \(event?.name ?? "")"),
                    message: Text("\(pass.holderName) · \(pass.passId) · \(pass.seatLine)"),
                    preview: SharePreview(pass.passId, image: qrImage)
                ) {
                    Label("Share QR Code", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(FilledActionStyle(fill: Color(hex: 0x222224), foreground: .white))

                Button {
                    UIPasteboard.general.string = pass.passId
                    appState.showToast("Pass ID copied", icon: "doc.on.doc.fill")
                } label: {
                    Label("Copy Pass ID", systemImage: "doc.on.doc")
                }
                .buttonStyle(FilledActionStyle(fill: Color(hex: 0xF5F5F7), foreground: Color(hex: 0x222224)))
            }
            .padding(20)
            .background(Color.white)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 18, y: 10)
    }

    private func cardRow(_ key: String, _ value: String, last: Bool = false) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(key)
                    .foregroundStyle(Color(hex: 0x8E8E93))
                Spacer(minLength: 12)
                Text(value)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color(hex: 0x1C1C1E))
                    .multilineTextAlignment(.trailing)
                    .lineLimit(2)
            }
            .font(.system(size: 13.5))
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            if !last {
                Rectangle()
                    .fill(Color.black.opacity(0.06))
                    .frame(height: 1)
            }
        }
    }
}

struct PassQRSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    let passID: UUID
    @State private var confirmRevoke = false

    var body: some View {
        NavigationStack {
            ScrollView {
                if let pass = appState.pass(id: passID) {
                    VStack(spacing: 14) {
                        PassQRCard(pass: pass)
                        Button(role: .destructive) {
                            confirmRevoke = true
                        } label: {
                            Label("Revoke Pass", systemImage: "trash")
                        }
                        .buttonStyle(FilledActionStyle(fill: Color.red.opacity(0.12), foreground: .red))
                    }
                    .padding(20)
                } else {
                    ContentUnavailableView("Pass Revoked", systemImage: "qrcode")
                        .padding(.top, 80)
                }
            }
            .scrollIndicators(.hidden)
            .background(VColor.background.ignoresSafeArea())
            .navigationTitle("Attendee Pass")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .alert("Revoke this pass?", isPresented: $confirmRevoke) {
                Button("Revoke", role: .destructive) {
                    appState.deletePass(id: passID)
                    appState.showToast("Pass revoked", icon: "trash.fill")
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The attendee will no longer be able to scan it into their wallet.")
            }
        }
        .toastHost()
    }
}

struct OrganizerPinsView: View {
    @Environment(AppState.self) private var appState
    @State private var selectedEventID: UUID?
    @State private var showPicker = false
    @State private var cameraPosition: MapCameraPosition = .automatic

    private var selectedEvent: Event? {
        guard let selectedEventID else { return nil }
        return appState.event(id: selectedEventID)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if appState.events.isEmpty {
                    ContentUnavailableView("No Events", systemImage: "mappin.slash", description: Text("Create an event in the Events tab, then drop its Parking and Gate pins here."))
                        .padding(.top, 60)
                } else {
                    HStack {
                        Text("Event")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(VColor.text)
                        Spacer()
                        Picker("Event", selection: $selectedEventID) {
                            ForEach(appState.sortedEvents) { event in
                                Text(event.name).tag(Optional(event.id))
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(VColor.accent)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .vCard(radius: 16)

                    if let event = selectedEvent {
                        pinsContent(event)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(VColor.background.ignoresSafeArea())
        .navigationTitle("Venue Pins")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                OrganizerAccountMenu()
            }
        }
        .onAppear {
            if selectedEvent == nil {
                selectedEventID = appState.sortedEvents.first?.id
            }
        }
        .sheet(isPresented: $showPicker) {
            if let event = selectedEvent {
                MapPinPickerView(mode: .venuePins(eventID: event.id), initialCoordinate: event.location.coordinate)
            }
        }
    }

    private func pinsContent(_ event: Event) -> some View {
        let eventPins = appState.pins(for: event.id)
        let lots = eventPins.filter { $0.kind == .parking }
        let gates = eventPins.filter { $0.kind == .gate }

        return VStack(alignment: .leading, spacing: 14) {
            Map(position: $cameraPosition) {
                Marker(event.venueName, systemImage: "star.fill", coordinate: event.location.coordinate)
                    .tint(VColor.accent)
                ForEach(eventPins) { pin in
                    Annotation(pin.name, coordinate: pin.point.coordinate) {
                        PinBadge(kind: pin.kind, size: 28)
                    }
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .id([event.id] + eventPins.map(\.id))
            .frame(height: 300)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(VColor.hair, lineWidth: 1))

            Button {
                showPicker = true
            } label: {
                Label("Drop New Pins on Map", systemImage: "mappin.and.ellipse")
            }
            .buttonStyle(.vPrimary)

            SectionLabel("Parking · \(lots.count)")
                .padding(.top, 8)
            if lots.isEmpty {
                EmptyHint("No parking pins yet.")
                    .vCard(radius: 16)
            } else {
                ForEach(lots) { pin in
                    PinRow(pin: pin) {
                        appState.deletePin(id: pin.id)
                        appState.showToast("Removed \(pin.name)", icon: "trash.fill")
                    }
                }
            }

            SectionLabel("Gates · \(gates.count)")
                .padding(.top, 8)
            if gates.isEmpty {
                EmptyHint("No gate pins yet.")
                    .vCard(radius: 16)
            } else {
                ForEach(gates) { pin in
                    PinRow(pin: pin) {
                        appState.deletePin(id: pin.id)
                        appState.showToast("Removed \(pin.name)", icon: "trash.fill")
                    }
                }
            }
        }
    }
}

struct OrganizerPassesView: View {
    @Environment(AppState.self) private var appState
    @State private var showAssign = false
    @State private var sheetPass: PassSheetItem?
    @State private var search = ""

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if appState.passes.isEmpty {
                    ContentUnavailableView("No Passes Yet", systemImage: "qrcode", description: Text("Assign a pass to generate a scannable QR code for an attendee."))
                        .padding(.top, 60)
                }

                ForEach(appState.sortedEvents) { event in
                    let items = filtered(appState.passes(for: event.id))
                    if !items.isEmpty {
                        SectionLabel("\(event.name) · \(items.count)")
                            .padding(.top, 10)
                        ForEach(items) { pass in
                            Button {
                                sheetPass = PassSheetItem(id: pass.id)
                            } label: {
                                OrganizerPassRow(pass: pass)
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(VColor.background.ignoresSafeArea())
        .searchable(text: $search, prompt: "Search name or pass ID")
        .navigationTitle("Passes")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    showAssign = true
                } label: {
                    Image(systemName: "plus")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                OrganizerAccountMenu()
            }
        }
        .sheet(isPresented: $showAssign) {
            AssignPassView(preselectedEventID: nil)
        }
        .sheet(item: $sheetPass) { item in
            PassQRSheet(passID: item.id)
        }
    }

    private func filtered(_ passes: [Pass]) -> [Pass] {
        let query = search.trimmed
        guard !query.isEmpty else { return passes }
        return passes.filter {
            $0.holderName.localizedCaseInsensitiveContains(query)
                || $0.passId.localizedCaseInsensitiveContains(query)
                || $0.section.localizedCaseInsensitiveContains(query)
        }
    }
}
