import SwiftUI
import MapKit

struct PendingZone: Identifiable {
    let id = UUID()
    var zone: BlueprintZone
    var isNew: Bool
}

struct VenueBuilderView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    let eventID: UUID

    enum DrawMode: String, CaseIterable, Identifiable {
        case browse = "Select"
        case block = "Block"
        case stage = "Stage"
        case path = "Walkway"
        var id: String { rawValue }

        var icon: String {
            switch self {
            case .browse:
                return "hand.point.up.left"
            case .block:
                return "square.stack.3d.up"
            case .stage:
                return "theatermasks"
            case .path:
                return "point.topleft.down.to.point.bottomright.curvepath"
            }
        }
    }

    @State private var blueprint: VenueBlueprint?
    @State private var mode: DrawMode = .browse
    @State private var draftPoints: [CLLocationCoordinate2D] = []
    @State private var closeLoop = false
    @State private var position: MapCameraPosition = .automatic
    @State private var mapCenter = DemoData.defaultVenue.coordinate
    @State private var pendingZone: PendingZone?
    @State private var selectedZoneID: UUID?
    @State private var selectedPathID: UUID?
    @State private var showTemplates = false
    @State private var showPreview = false
    @State private var hasChanges = false
    @State private var isSaving = false
    @State private var confirmClose = false

    private var event: Event? {
        appState.event(id: eventID)
    }

    private var projection: LocalProjection {
        LocalProjection(origin: blueprint?.origin.coordinate ?? event?.location.coordinate ?? DemoData.defaultVenue.coordinate)
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                mapLayer
                    .ignoresSafeArea(edges: .bottom)
                bottomPanel
            }
            .safeAreaInset(edge: .top) {
                modeBar
            }
            .navigationTitle("3D Venue Builder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        if hasChanges {
                            confirmClose = true
                        } else {
                            dismiss()
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        save()
                    } label: {
                        if isSaving {
                            ProgressView()
                        } else {
                            Text("Save")
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(!hasChanges || isSaving)
                }
            }
            .alert("Discard unsaved changes?", isPresented: $confirmClose) {
                Button("Discard", role: .destructive) {
                    dismiss()
                }
                Button("Keep Editing", role: .cancel) {}
            }
            .sheet(item: $pendingZone) { pending in
                ZoneEditorSheet(pending: pending, sections: event?.sections ?? []) { zone in
                    apply(zone)
                } onDelete: {
                    deleteZone(pending.zone.id)
                }
            }
            .sheet(isPresented: $showTemplates) {
                TemplateSheet(hasExisting: !(blueprint?.zones.isEmpty ?? true)) { template, options, replace in
                    generate(template, options: options, replace: replace)
                }
            }
            .fullScreenCover(isPresented: $showPreview) {
                if let blueprint {
                    VenueGuideView(eventID: eventID, passID: nil, previewBlueprint: blueprint)
                        .toastHost()
                }
            }
        }
        .toastHost()
        .onAppear(perform: load)
    }

    private var modeBar: some View {
        HStack(spacing: 6) {
            ForEach(DrawMode.allCases) { item in
                Button {
                    mode = item
                    draftPoints = []
                    selectedZoneID = nil
                    selectedPathID = nil
                    closeLoop = false
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: item.icon)
                            .font(.system(size: 15, weight: .semibold))
                        Text(item.rawValue)
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .foregroundStyle(mode == item ? Color.white : VColor.text)
                    .background(mode == item ? VColor.accent : Color.clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(5)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.top, 4)
    }

    private var mapLayer: some View {
        MapReader { proxy in
            Map(position: $position) {
                if let blueprint {
                    ForEach(blueprint.zones) { zone in
                        let color = zoneColor(zone)
                        MapPolygon(coordinates: zone.polygon.map(projection.coordinate))
                            .foregroundStyle(color.opacity(selectedZoneID == zone.id ? 0.6 : 0.35))
                            .stroke(color, lineWidth: selectedZoneID == zone.id ? 3 : 1.5)
                        Annotation("", coordinate: projection.coordinate(zone.polygon.centroid)) {
                            Text(zone.name)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(.black.opacity(0.6), in: Capsule())
                        }
                    }
                    ForEach(blueprint.paths) { path in
                        MapPolyline(coordinates: (path.isClosed ? path.points + path.points.prefix(1) : path.points).map(projection.coordinate))
                            .stroke(selectedPathID == path.id ? Color.yellow : Color.white.opacity(0.85), style: StrokeStyle(lineWidth: selectedPathID == path.id ? 5 : 3, lineCap: .round, dash: [6, 4]))
                    }
                    Marker("Venue centre", systemImage: "scope", coordinate: blueprint.origin.coordinate)
                        .tint(VColor.accent)
                }

                ForEach(appState.pins(for: eventID)) { pin in
                    Annotation(pin.name, coordinate: pin.point.coordinate) {
                        PinBadge(kind: pin.kind, size: 26)
                    }
                }

                if !draftPoints.isEmpty {
                    MapPolyline(coordinates: draftPoints + ((mode != .path || closeLoop) && draftPoints.count > 2 ? [draftPoints[0]] : []))
                        .stroke(Color.yellow, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    ForEach(Array(draftPoints.enumerated()), id: \.offset) { index, point in
                        Annotation("", coordinate: point) {
                            Circle()
                                .fill(index == 0 ? Color.yellow : Color.white)
                                .frame(width: 12, height: 12)
                                .overlay(Circle().strokeBorder(.black.opacity(0.5), lineWidth: 1))
                        }
                    }
                }
            }
            .mapStyle(.hybrid(elevation: .realistic))
            .mapControls {
                MapCompass()
                MapScaleView()
            }
            .onMapCameraChange(frequency: .onEnd) { context in
                mapCenter = context.region.center
            }
            .onTapGesture(coordinateSpace: .local) { location in
                guard let coordinate = proxy.convert(location, from: .local) else { return }
                handleTap(coordinate)
            }
        }
    }

    private var bottomPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            if mode != .browse {
                drawingControls
            } else if let zoneID = selectedZoneID, let zone = blueprint?.zones.first(where: { $0.id == zoneID }) {
                selectedZoneControls(zone)
            } else if let pathID = selectedPathID, let path = blueprint?.paths.first(where: { $0.id == pathID }) {
                selectedPathControls(path)
            } else {
                overviewControls
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
    }

    private var overviewControls: some View {
        let zones = blueprint?.zones ?? []
        let blocks = zones.filter { $0.kind == .block }
        let linked = blocks.filter { $0.sectionName != nil }.count
        let unlinked = (event?.sections ?? []).filter { section in
            !blocks.contains { ($0.sectionName ?? "").caseInsensitiveCompare(section) == .orderedSame }
        }

        return VStack(alignment: .leading, spacing: 10) {
            Text("\(blocks.count) blocks · \(zones.count - blocks.count) stage · \(blueprint?.paths.count ?? 0) walkways")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(VColor.text)
            Text(unlinked.isEmpty
                 ? "All \(linked) ticket sections are linked to blocks. Attendees will get 3D seat guidance."
                 : "Not linked yet: \(unlinked.joined(separator: ", ")). Tap a block to link it.")
                .font(.system(size: 12.5))
                .foregroundStyle(unlinked.isEmpty ? VColor.success : VColor.warn)
            HStack(spacing: 8) {
                Button {
                    showTemplates = true
                } label: {
                    Label("Templates", systemImage: "wand.and.stars")
                }
                .buttonStyle(.vSecondary)
                Button {
                    showPreview = true
                } label: {
                    Label("3D Preview", systemImage: "view.3d")
                }
                .buttonStyle(.vPrimary)
                .disabled(zones.isEmpty)
            }
            Text("Tip: pan the map so the venue is centred, then use Templates — or pick Block / Stage / Walkway above and tap the corners.")
                .font(.system(size: 11.5))
                .foregroundStyle(VColor.gray)
        }
    }

    private var drawingControls: some View {
        let needed = mode == .path ? 2 : 3
        return VStack(alignment: .leading, spacing: 10) {
            Text(mode == .path ? "Tap along the walkway" : "Tap each corner of the \(mode == .stage ? "stage" : "block")")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(VColor.text)
            Text("\(draftPoints.count) point\(draftPoints.count == 1 ? "" : "s") · need at least \(needed)")
                .font(.system(size: 12.5))
                .foregroundStyle(VColor.gray)
            if mode == .path {
                Toggle("Loop back to start (ring concourse)", isOn: $closeLoop)
                    .font(.system(size: 13))
                    .tint(VColor.accent)
            }
            HStack(spacing: 8) {
                Button {
                    if !draftPoints.isEmpty {
                        draftPoints.removeLast()
                    }
                } label: {
                    Label("Undo", systemImage: "arrow.uturn.backward")
                }
                .buttonStyle(.vSecondary)
                .disabled(draftPoints.isEmpty)

                Button {
                    finishDrawing()
                } label: {
                    Label("Finish", systemImage: "checkmark")
                }
                .buttonStyle(.vPrimary)
                .disabled(draftPoints.count < needed)
            }
        }
    }

    private func selectedZoneControls(_ zone: BlueprintZone) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(zone.name)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(VColor.text)
                    Text(zone.kind == .block
                         ? "\(zone.sectionName.map { "Linked to \($0)" } ?? "Not linked to a ticket section") · \(zone.tiers) rows · \(String(format: "%.1f", zone.rise)) m rise"
                         : "Stage · \(String(format: "%.1f", zone.rise)) m high")
                        .font(.system(size: 12.5))
                        .foregroundStyle(zone.sectionName == nil && zone.kind == .block ? VColor.warn : VColor.gray)
                }
                Spacer()
                Button {
                    selectedZoneID = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(VColor.gray)
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 8) {
                Button {
                    pendingZone = PendingZone(zone: zone, isNew: false)
                } label: {
                    Label("Edit", systemImage: "slider.horizontal.3")
                }
                .buttonStyle(.vPrimary)
                Button(role: .destructive) {
                    deleteZone(zone.id)
                } label: {
                    Label("Delete", systemImage: "trash")
                }
                .buttonStyle(FilledActionStyle(fill: Color.red.opacity(0.12), foreground: .red))
            }
        }
    }

    private func selectedPathControls(_ path: BlueprintPath) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(path.name)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(VColor.text)
            Text("\(path.points.count) points\(path.isClosed ? " · loop" : "") · used for indoor routing")
                .font(.system(size: 12.5))
                .foregroundStyle(VColor.gray)
            HStack(spacing: 8) {
                Button {
                    selectedPathID = nil
                } label: {
                    Text("Done")
                }
                .buttonStyle(.vSecondary)
                Button(role: .destructive) {
                    blueprint?.paths.removeAll { $0.id == path.id }
                    selectedPathID = nil
                    hasChanges = true
                } label: {
                    Label("Delete", systemImage: "trash")
                }
                .buttonStyle(FilledActionStyle(fill: Color.red.opacity(0.12), foreground: .red))
            }
        }
    }

    private func zoneColor(_ zone: BlueprintZone) -> Color {
        switch zone.kind {
        case .stage:
            return Color(hex: 0xFF9F0A)
        case .block:
            return zone.sectionName == nil ? Color(hex: 0xC7C7CC) : VColor.accent
        }
    }

    private func load() {
        guard blueprint == nil, let event else { return }
        if let existing = appState.blueprint(for: eventID) {
            blueprint = existing
        } else {
            blueprint = VenueBlueprint(eventId: eventID, origin: event.location, zones: [], paths: [], updatedAt: Date())
        }
        mapCenter = event.location.coordinate
        position = .camera(MapCamera(centerCoordinate: event.location.coordinate, distance: 450, heading: 0, pitch: 0))
    }

    private func handleTap(_ coordinate: CLLocationCoordinate2D) {
        switch mode {
        case .browse:
            let point = projection.point(coordinate)
            if let zone = blueprint?.zones.reversed().first(where: { $0.polygon.contains(point) }) {
                selectedZoneID = zone.id
                selectedPathID = nil
            } else if let path = blueprint?.paths.first(where: { path in
                path.points.contains { $0.distance(to: point) < 6 }
            }) {
                selectedPathID = path.id
                selectedZoneID = nil
            } else {
                selectedZoneID = nil
                selectedPathID = nil
            }
        case .block, .stage, .path:
            draftPoints.append(coordinate)
        }
    }

    private func finishDrawing() {
        let points = draftPoints.map(projection.point)
        switch mode {
        case .browse:
            return
        case .path:
            let count = (blueprint?.paths.count ?? 0) + 1
            blueprint?.paths.append(BlueprintPath(name: closeLoop ? "Concourse \(count)" : "Walkway \(count)", points: points, isClosed: closeLoop))
            hasChanges = true
        case .block:
            let index = (blueprint?.zones.filter { $0.kind == .block }.count ?? 0)
            let sections = event?.sections ?? []
            let usedSections = Set(blueprint?.zones.compactMap(\.sectionName) ?? [])
            let suggestion = sections.first { !usedSections.contains($0) }
            pendingZone = PendingZone(
                zone: BlueprintZone(name: suggestion ?? "Block \(index + 1)", kind: .block, polygon: points, sectionName: suggestion, tiers: 12, rise: 5),
                isNew: true
            )
        case .stage:
            pendingZone = PendingZone(
                zone: BlueprintZone(name: "Stage", kind: .stage, polygon: points, sectionName: nil, tiers: 0, rise: 1.2),
                isNew: true
            )
        }
        draftPoints = []
        closeLoop = false
        mode = .browse
    }

    private func apply(_ zone: BlueprintZone) {
        guard blueprint != nil else { return }
        if let index = blueprint?.zones.firstIndex(where: { $0.id == zone.id }) {
            blueprint?.zones[index] = zone
        } else {
            blueprint?.zones.append(zone)
        }
        selectedZoneID = zone.id
        hasChanges = true
    }

    private func deleteZone(_ id: UUID) {
        blueprint?.zones.removeAll { $0.id == id }
        selectedZoneID = nil
        hasChanges = true
    }

    private func generate(_ template: VenueTemplate, options: TemplateOptions, replace: Bool) {
        guard blueprint != nil else { return }
        let center = projection.point(mapCenter)
        let result = BlueprintTemplates.generate(template, options: options, center: center, sections: event?.sections ?? [])
        if replace {
            blueprint?.zones = result.zones
            blueprint?.paths = result.paths
        } else {
            blueprint?.zones.append(contentsOf: result.zones)
            blueprint?.paths.append(contentsOf: result.paths)
        }
        hasChanges = true
        appState.showToast("\(template.rawValue) generated — tap blocks to fine-tune", icon: "wand.and.stars")
    }

    private func save() {
        guard var blueprint else { return }
        blueprint.updatedAt = Date()
        self.blueprint = blueprint
        isSaving = true
        Task {
            let success = await appState.saveBlueprint(blueprint)
            isSaving = false
            if success {
                hasChanges = false
            }
        }
    }
}

struct ZoneEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let pending: PendingZone
    let sections: [String]
    let onSave: (BlueprintZone) -> Void
    let onDelete: () -> Void

    @State private var zone: BlueprintZone

    init(pending: PendingZone, sections: [String], onSave: @escaping (BlueprintZone) -> Void, onDelete: @escaping () -> Void) {
        self.pending = pending
        self.sections = sections
        self.onSave = onSave
        self.onDelete = onDelete
        _zone = State(initialValue: pending.zone)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(zone.kind.title) {
                    TextField("Name", text: $zone.name)
                    if zone.kind == .block {
                        Picker("Ticket section", selection: $zone.sectionName) {
                            Text("Not linked").tag(String?.none)
                            ForEach(sections, id: \.self) { section in
                                Text(section).tag(Optional(section))
                            }
                        }
                    }
                }

                if zone.kind == .block {
                    Section {
                        Stepper(value: $zone.tiers, in: 1...80) {
                            LabeledContent("Rows", value: "\(zone.tiers)")
                        }
                        Stepper(value: $zone.rise, in: 0...40, step: 0.5) {
                            LabeledContent("Height at back row", value: String(format: "%.1f m", zone.rise))
                        }
                    } header: {
                        Text("Seating")
                    } footer: {
                        Text("Rows rise from the front (nearest the stage) to the back. Use 0–0.5 m for flat lawns, 4–12 m for stands.")
                    }
                } else {
                    Section("Stage") {
                        Stepper(value: $zone.rise, in: 0...6, step: 0.2) {
                            LabeledContent("Height", value: String(format: "%.1f m", zone.rise))
                        }
                    }
                }

                if !pending.isNew {
                    Section {
                        Button("Delete \(zone.kind == .block ? "Block" : "Stage")", role: .destructive) {
                            onDelete()
                            dismiss()
                        }
                    }
                }
            }
            .onChange(of: zone.sectionName) { _, newValue in
                if let newValue, pending.isNew {
                    zone.name = newValue
                }
            }
            .navigationTitle(pending.isNew ? "New \(zone.kind == .block ? "Block" : "Stage")" : "Edit \(zone.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(pending.isNew ? "Add" : "Save") {
                        onSave(zone)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(zone.name.trimmed.isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct TemplateSheet: View {
    @Environment(\.dismiss) private var dismiss
    let hasExisting: Bool
    let onGenerate: (VenueTemplate, TemplateOptions, Bool) -> Void

    @State private var template: VenueTemplate = .lawn
    @State private var options = VenueTemplate.lawn.defaults
    @State private var replace = true

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Template", selection: $template) {
                        ForEach(VenueTemplate.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } footer: {
                    Text("Generated at the centre of the map. Ticket sections are assigned to blocks in order.")
                }

                Section("Layout") {
                    Stepper(value: $options.blocks, in: 1...32) {
                        LabeledContent("Seating blocks", value: "\(options.blocks)")
                    }
                    Stepper(value: $options.width, in: 10...400, step: 5) {
                        LabeledContent(template.widthLabel, value: "\(Int(options.width)) m")
                    }
                    Stepper(value: $options.depth, in: 5...200, step: 1) {
                        LabeledContent(template.depthLabel, value: "\(Int(options.depth)) m")
                    }
                    Stepper(value: $options.tiers, in: 1...80) {
                        LabeledContent("Rows per block", value: "\(options.tiers)")
                    }
                    Stepper(value: $options.rise, in: 0...40, step: 0.5) {
                        LabeledContent("Back-row height", value: String(format: "%.1f m", options.rise))
                    }
                    VStack(alignment: .leading) {
                        LabeledContent("Rotation", value: "\(Int(options.rotation))°")
                        Slider(value: $options.rotation, in: 0...359, step: 1)
                    }
                }

                if hasExisting {
                    Section {
                        Toggle("Replace current layout", isOn: $replace)
                    }
                }
            }
            .onChange(of: template) { _, newValue in
                options = newValue.defaults
            }
            .navigationTitle("Venue Templates")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Generate") {
                        onGenerate(template, options, replace || !hasExisting)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}
