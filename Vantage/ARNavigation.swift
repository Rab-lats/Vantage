import SwiftUI
import ARKit
import SceneKit
import Vision
import UIKit

struct GateAnchor: Identifiable, Hashable {
    let id: String
    let name: String
    let point: BlueprintPoint
}

@MainActor
@Observable
final class ARNavigator: NSObject, ARSessionDelegate {
    enum Phase {
        case scanning
        case navigating
        case arrived
    }

    var phase: Phase = .scanning
    var trackingNote: String? = "Initialising camera…"
    var instruction = ""
    var remaining: Double = 0
    var isOffRoute = false
    var userPoint: BlueprintPoint?
    var navPath: [BlueprintPoint] = []
    var zones: [BlueprintZone] = []
    var targetZoneID: UUID?
    var gates: [GateAnchor] = []
    var startGateName = ""
    var seatLabel = ""
    var headingOffset: Double = 0 {
        didSet {
            rebuildNodes()
        }
    }

    @ObservationIgnored let pathRoot = SCNNode()
    @ObservationIgnored private weak var sceneView: ARSCNView?
    @ObservationIgnored private var blueprint: VenueBlueprint?
    @ObservationIgnored private var pass: Pass?
    @ObservationIgnored private var zone: BlueprintZone?
    @ObservationIgnored private var seatHeight: Double = 0
    @ObservationIgnored private var anchorBlueprint: BlueprintPoint?
    @ObservationIgnored private var anchorAR: SIMD3<Float>?
    @ObservationIgnored private var isDetecting = false
    @ObservationIgnored private var lastQRCheck: TimeInterval = 0
    @ObservationIgnored private var lastGuidance: TimeInterval = 0

    func configure(blueprint: VenueBlueprint, pass: Pass, zone: BlueprintZone, gates: [GateAnchor]) {
        self.blueprint = blueprint
        self.pass = pass
        self.zone = zone
        self.zones = blueprint.zones
        self.targetZoneID = zone.id
        self.gates = gates
        self.seatLabel = "ROW \(pass.row) · SEAT \(pass.seat)"
    }

    func start(on view: ARSCNView) {
        sceneView = view
        view.session.delegate = self
        view.scene.rootNode.addChildNode(pathRoot)
        let configuration = ARWorldTrackingConfiguration()
        configuration.worldAlignment = .gravityAndHeading
        configuration.planeDetection = [.horizontal]
        view.session.run(configuration, options: [.resetTracking, .removeExistingAnchors])
    }

    func stop() {
        sceneView?.session.pause()
    }

    func recalibrate() {
        anchorAR = nil
        anchorBlueprint = nil
        pathRoot.childNodes.forEach { $0.removeFromParentNode() }
        userPoint = nil
        phase = .scanning
    }

    func calibrate(gateID: String) {
        guard let gate = gates.first(where: { $0.id == gateID }),
              let blueprint, let pass, let zone,
              let view = sceneView, let frame = view.session.currentFrame else { return }

        let camera = frame.camera.transform.columns.3
        var floorY = camera.y - 1.4
        let center = CGPoint(x: view.bounds.midX, y: view.bounds.maxY * 0.8)
        if let query = view.raycastQuery(from: center, allowing: .estimatedPlane, alignment: .horizontal),
           let hit = view.session.raycast(query).first {
            let candidate = hit.worldTransform.columns.3.y
            if candidate < camera.y - 0.5 {
                floorY = candidate
            }
        }

        let route = VenueRouter.route(from: gate.point, startName: gate.name, to: zone, pass: pass, blueprint: blueprint)
        navPath = route.points + [route.seat]
        seatHeight = route.seatHeight
        anchorBlueprint = gate.point
        anchorAR = SIMD3<Float>(camera.x, floorY, camera.z)
        startGateName = gate.name
        userPoint = gate.point
        isOffRoute = false
        phase = .navigating
        rebuildNodes()
        updateGuidance(user: gate.point)
    }

    nonisolated func session(_ session: ARSession, didUpdate frame: ARFrame) {
        let timestamp = frame.timestamp
        let position = frame.camera.transform.columns.3
        let buffer = frame.capturedImage
        MainActor.assumeIsolated {
            self.handleFrame(timestamp: timestamp, position: SIMD3<Float>(position.x, position.y, position.z), buffer: buffer)
        }
    }

    nonisolated func session(_ session: ARSession, cameraDidChangeTrackingState camera: ARCamera) {
        let note: String?
        switch camera.trackingState {
        case .normal:
            note = nil
        case .notAvailable:
            note = "AR tracking unavailable"
        case .limited(let reason):
            switch reason {
            case .initializing:
                note = "Initialising — move the phone slowly"
            case .excessiveMotion:
                note = "Slow down a little"
            case .insufficientFeatures:
                note = "Point at the ground or walls with more detail"
            case .relocalizing:
                note = "Relocating…"
            @unknown default:
                note = "Tracking limited"
            }
        }
        MainActor.assumeIsolated {
            self.trackingNote = note
        }
    }

    private func handleFrame(timestamp: TimeInterval, position: SIMD3<Float>, buffer: CVPixelBuffer) {
        switch phase {
        case .scanning:
            if !isDetecting, timestamp - lastQRCheck > 0.4 {
                lastQRCheck = timestamp
                detectQR(in: buffer)
            }
        case .navigating:
            guard timestamp - lastGuidance > 0.25 else { return }
            lastGuidance = timestamp
            let point = blueprintPoint(from: position)
            userPoint = point
            updateGuidance(user: point)
        case .arrived:
            return
        }
    }

    private func detectQR(in buffer: CVPixelBuffer) {
        isDetecting = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let request = VNDetectBarcodesRequest()
            request.symbologies = [.qr]
            try? VNImageRequestHandler(cvPixelBuffer: buffer, orientation: .right).perform([request])
            let payloads = (request.results ?? []).compactMap { $0.payloadStringValue }
            Task { @MainActor in
                self?.handleQR(payloads)
            }
        }
    }

    private func handleQR(_ payloads: [String]) {
        isDetecting = false
        guard phase == .scanning else { return }
        for payload in payloads {
            guard let range = payload.range(of: "vantage://anchor/", options: .caseInsensitive) else { continue }
            let id = String(payload[range.upperBound...]).trimmed
            if gates.contains(where: { $0.id.caseInsensitiveCompare(id) == .orderedSame }),
               let match = gates.first(where: { $0.id.caseInsensitiveCompare(id) == .orderedSame }) {
                calibrate(gateID: match.id)
                return
            }
        }
    }

    private func arPoint(_ point: BlueprintPoint, height: Double = 0) -> SCNVector3 {
        guard let anchorBlueprint, let anchorAR else { return SCNVector3Zero }
        let delta = (point - anchorBlueprint).rotated(by: headingOffset * .pi / 180)
        return SCNVector3(anchorAR.x + Float(delta.x), anchorAR.y + Float(height), anchorAR.z - Float(delta.y))
    }

    private func blueprintPoint(from position: SIMD3<Float>) -> BlueprintPoint {
        guard let anchorBlueprint, let anchorAR else { return BlueprintPoint(x: 0, y: 0) }
        let delta = BlueprintPoint(x: Double(position.x - anchorAR.x), y: Double(-(position.z - anchorAR.z)))
        return delta.rotated(by: -headingOffset * .pi / 180) + anchorBlueprint
    }

    private func rebuildNodes() {
        pathRoot.childNodes.forEach { $0.removeFromParentNode() }
        guard anchorAR != nil, navPath.count > 1 else { return }

        var order = 0
        for (start, end) in zip(navPath, navPath.dropFirst()) {
            let length = start.distance(to: end)
            let steps = max(1, Int(length / 1.2))
            let direction = (end - start).normalized
            for step in 0..<steps {
                let point = start + (end - start) * (Double(step) / Double(steps))
                pathRoot.addChildNode(arrowNode(at: point, direction: direction, order: order))
                order += 1
            }
        }

        guard let seat = navPath.last else { return }
        let base = arPoint(seat, height: seatHeight)

        let beacon = SCNNode(geometry: glowing(SCNCylinder(radius: 0.06, height: 3), color: UIColor(hex: 0xFFD60A, alpha: 0.75)))
        beacon.position = SCNVector3(base.x, base.y + 1.5, base.z)
        pathRoot.addChildNode(beacon)

        let marker = SCNNode(geometry: glowing(SCNSphere(radius: 0.25), color: UIColor(hex: 0xFFD60A)))
        marker.position = SCNVector3(base.x, base.y + 1.1, base.z)
        marker.runAction(.repeatForever(.sequence([.scale(to: 1.3, duration: 0.6), .scale(to: 1, duration: 0.6)])))
        pathRoot.addChildNode(marker)

        let label = textNode(seatLabel)
        label.position = SCNVector3(base.x, base.y + 3.2, base.z)
        pathRoot.addChildNode(label)
    }

    private func arrowNode(at point: BlueprintPoint, direction: BlueprintPoint, order: Int) -> SCNNode {
        let rotated = direction.rotated(by: headingOffset * .pi / 180)
        let dx = rotated.x
        let dz = -rotated.y
        let holder = SCNNode()
        holder.position = arPoint(point, height: 0.03)
        holder.eulerAngles.y = Float(atan2(-dx, -dz))

        let plane = SCNPlane(width: 0.55, height: 0.55)
        let material = SCNMaterial()
        material.diffuse.contents = Self.arrowImage
        material.emission.contents = Self.arrowImage
        material.lightingModel = .constant
        material.isDoubleSided = true
        material.writesToDepthBuffer = false
        plane.materials = [material]
        let arrow = SCNNode(geometry: plane)
        arrow.eulerAngles.x = -.pi / 2
        holder.addChildNode(arrow)

        holder.opacity = 0.35
        holder.runAction(.sequence([
            .wait(duration: Double(order % 12) * 0.12),
            .repeatForever(.sequence([
                .fadeOpacity(to: 1, duration: 0.3),
                .fadeOpacity(to: 0.35, duration: 0.3),
                .wait(duration: 0.84)
            ]))
        ]))
        return holder
    }

    private func glowing(_ geometry: SCNGeometry, color: UIColor) -> SCNGeometry {
        let material = SCNMaterial()
        material.diffuse.contents = color
        material.emission.contents = color
        material.lightingModel = .constant
        material.transparency = color.cgColor.alpha
        geometry.materials = [material]
        return geometry
    }

    private func textNode(_ text: String) -> SCNNode {
        let geometry = SCNText(string: text, extrusionDepth: 0.01)
        geometry.font = UIFont.systemFont(ofSize: 0.28, weight: .heavy)
        geometry.flatness = 0.005
        let material = SCNMaterial()
        material.diffuse.contents = UIColor(hex: 0xFFD60A)
        material.emission.contents = UIColor(hex: 0xFFD60A)
        material.lightingModel = .constant
        geometry.materials = [material]
        let node = SCNNode(geometry: geometry)
        let (minBound, maxBound) = node.boundingBox
        node.pivot = SCNMatrix4MakeTranslation((maxBound.x + minBound.x) / 2, minBound.y, 0)
        let holder = SCNNode()
        holder.addChildNode(node)
        holder.constraints = [SCNBillboardConstraint()]
        return holder
    }

    private static let arrowImage: UIImage = {
        let configuration = UIImage.SymbolConfiguration(pointSize: 140, weight: .heavy)
        let symbol = UIImage(systemName: "chevron.up", withConfiguration: configuration)?
            .withTintColor(UIColor(hex: 0x34C759), renderingMode: .alwaysOriginal)
        let size = CGSize(width: 200, height: 200)
        return UIGraphicsImageRenderer(size: size).image { _ in
            guard let symbol else { return }
            let aspect = symbol.size.width / max(symbol.size.height, 1)
            let height: CGFloat = 150
            let width = height * aspect
            symbol.draw(in: CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height))
        }
    }()

    private func updateGuidance(user: BlueprintPoint) {
        guard navPath.count > 1, let seat = navPath.last else { return }

        var bestIndex = 0
        var bestDistance = Double.infinity
        var bestProjection = navPath[0]
        for index in 0..<(navPath.count - 1) {
            let a = navPath[index]
            let b = navPath[index + 1]
            let ab = b - a
            let lengthSquared = ab.x * ab.x + ab.y * ab.y
            let t = lengthSquared > 0 ? max(0, min(1, ((user.x - a.x) * ab.x + (user.y - a.y) * ab.y) / lengthSquared)) : 0
            let projection = a + ab * t
            let distance = user.distance(to: projection)
            if distance < bestDistance {
                bestDistance = distance
                bestIndex = index
                bestProjection = projection
            }
        }

        var total = bestProjection.distance(to: navPath[bestIndex + 1])
        if bestIndex + 1 < navPath.count - 1 {
            for index in (bestIndex + 1)..<(navPath.count - 1) {
                total += navPath[index].distance(to: navPath[index + 1])
            }
        }
        remaining = total + bestDistance

        let seatDistance = user.distance(to: seat)
        if seatDistance < 2.5 {
            phase = .arrived
            instruction = "You've arrived"
            return
        }

        isOffRoute = bestDistance > 8
        if isOffRoute {
            instruction = "Off route — head back to the green arrows"
            return
        }

        let corner = bestIndex + 1
        let toCorner = user.distance(to: navPath[corner])
        if corner >= navPath.count - 1 {
            instruction = "Your seat is \(Int(seatDistance.rounded())) m ahead"
            return
        }

        let incoming = (navPath[corner] - navPath[bestIndex]).normalized
        let outgoing = (navPath[corner + 1] - navPath[corner]).normalized
        let cross = incoming.x * outgoing.y - incoming.y * outgoing.x
        let dot = incoming.x * outgoing.x + incoming.y * outgoing.y
        let angle = abs(atan2(cross, dot) * 180 / .pi)
        let turn: String
        if angle < 25 {
            turn = "Continue straight"
        } else if angle > 135 {
            turn = "Make a U-turn"
        } else {
            turn = cross > 0 ? "Turn left" : "Turn right"
        }
        if angle < 25 {
            instruction = "Go straight for \(Int(toCorner.rounded())) m"
        } else if toCorner < 3 {
            instruction = "\(turn) now"
        } else {
            instruction = "\(turn) in \(Int(toCorner.rounded())) m"
        }
    }
}

struct ARViewContainer: UIViewRepresentable {
    let navigator: ARNavigator

    func makeUIView(context: Context) -> ARSCNView {
        let view = ARSCNView()
        view.automaticallyUpdatesLighting = true
        view.autoenablesDefaultLighting = true
        navigator.start(on: view)
        return view
    }

    func updateUIView(_ view: ARSCNView, context: Context) {}

    static func dismantleUIView(_ view: ARSCNView, coordinator: ()) {
        view.session.pause()
    }
}

struct ARMiniMap: View {
    let zones: [BlueprintZone]
    let path: [BlueprintPoint]
    let target: UUID?
    let user: BlueprintPoint?

    var body: some View {
        Canvas { context, size in
            let points = zones.flatMap(\.polygon) + path + (user.map { [$0] } ?? [])
            guard let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
                  let minY = points.map(\.y).min(), let maxY = points.map(\.y).max() else { return }
            let pad = 8.0
            let width = max(maxX - minX, 1)
            let height = max(maxY - minY, 1)
            let scale = min((Double(size.width) - pad * 2) / width, (Double(size.height) - pad * 2) / height)
            let offsetX = (Double(size.width) - width * scale) / 2
            let offsetY = (Double(size.height) - height * scale) / 2

            func map(_ point: BlueprintPoint) -> CGPoint {
                CGPoint(x: offsetX + (point.x - minX) * scale, y: offsetY + (maxY - point.y) * scale)
            }

            for zone in zones where zone.polygon.count > 2 {
                var shape = Path()
                shape.move(to: map(zone.polygon[0]))
                for point in zone.polygon.dropFirst() {
                    shape.addLine(to: map(point))
                }
                shape.closeSubpath()
                let color: Color = zone.id == target ? VColor.accent : (zone.kind == .stage ? Color(hex: 0xFF9F0A) : Color.white.opacity(0.25))
                context.fill(shape, with: .color(color.opacity(zone.id == target ? 0.8 : 0.45)))
            }

            if path.count > 1 {
                var route = Path()
                route.move(to: map(path[0]))
                for point in path.dropFirst() {
                    route.addLine(to: map(point))
                }
                context.stroke(route, with: .color(VColor.success), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            }

            if let seat = path.last {
                let center = map(seat)
                context.fill(Path(ellipseIn: CGRect(x: center.x - 5, y: center.y - 5, width: 10, height: 10)), with: .color(Color(hex: 0xFFD60A)))
            }

            if let user {
                let center = map(user)
                context.fill(Path(ellipseIn: CGRect(x: center.x - 9, y: center.y - 9, width: 18, height: 18)), with: .color(Color(hex: 0x0A84FF).opacity(0.3)))
                context.fill(Path(ellipseIn: CGRect(x: center.x - 5, y: center.y - 5, width: 10, height: 10)), with: .color(Color(hex: 0x0A84FF)))
                context.stroke(Path(ellipseIn: CGRect(x: center.x - 5, y: center.y - 5, width: 10, height: 10)), with: .color(.white), lineWidth: 1.5)
            }
        }
        .overlay(alignment: .topTrailing) {
            Text("N ↑")
                .font(.system(size: 10, weight: .heavy))
                .foregroundStyle(.white.opacity(0.7))
                .padding(6)
        }
        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct ARSeatNavigatorView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    let passID: UUID

    @State private var navigator = ARNavigator()
    @State private var setupError: String?
    @State private var showAlign = false
    @State private var arrivedTrigger = 0

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if !ARWorldTrackingConfiguration.isSupported {
                unavailable("AR Not Supported Here", "AR navigation needs a real iPhone camera. Use the 3D Seat Guide in the Simulator.")
            } else if let setupError {
                unavailable("AR Navigation Unavailable", setupError)
            } else {
                ARViewContainer(navigator: navigator)
                    .ignoresSafeArea()
                overlay
            }
        }
        .environment(\.colorScheme, .dark)
        .onAppear(perform: configure)
        .onDisappear {
            navigator.stop()
        }
        .onChange(of: navigator.phase) { _, newValue in
            if newValue == .arrived {
                arrivedTrigger += 1
            }
        }
        .sensoryFeedback(.success, trigger: arrivedTrigger)
    }

    private func unavailable(_ title: String, _ message: String) -> some View {
        VStack(spacing: 18) {
            ContentUnavailableView(title, systemImage: "arkit", description: Text(message))
            Button("Close") {
                dismiss()
            }
            .buttonStyle(FilledActionStyle(fill: .white, foreground: .black))
            .padding(.horizontal, 40)
        }
    }

    private var overlay: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                CircleIconButton(systemName: "xmark", onDark: true) {
                    dismiss()
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("AR Seat Navigation")
                        .font(.system(size: 16, weight: .bold))
                    Text(navigator.seatLabel)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(hex: 0xFFD60A))
                }
                Spacer()
                if navigator.phase == .navigating {
                    CircleIconButton(systemName: "arrow.counterclockwise", onDark: true) {
                        navigator.recalibrate()
                    }
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.top, 8)

            if let note = navigator.trackingNote {
                Label(note, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color(hex: 0xFFD60A), in: Capsule())
                    .padding(.top, 10)
            }

            Spacer()

            switch navigator.phase {
            case .scanning:
                scanningOverlay
            case .navigating:
                navigatingCard
            case .arrived:
                arrivedCard
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: navigator.phase)
    }

    private var scanningOverlay: some View {
        VStack(spacing: 18) {
            ScanCorners()
                .stroke(.white, style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                .frame(width: 220, height: 220)

            VStack(alignment: .leading, spacing: 10) {
                Text("Scan the AR poster at your gate")
                    .font(.system(size: 16, weight: .bold))
                Text("Stand at the gate, face into the venue and hold your phone upright. No poster? Start from your gate below.")
                    .font(.system(size: 12.5))
                    .opacity(0.8)
                ForEach(navigator.gates) { gate in
                    Button {
                        navigator.calibrate(gateID: gate.id)
                    } label: {
                        Label("I'm at \(gate.name)", systemImage: "door.left.hand.open")
                    }
                    .buttonStyle(FilledActionStyle(fill: gate.id == startGateID ? VColor.success : Color.white.opacity(0.16), foreground: .white))
                }
            }
            .foregroundStyle(.white)
            .padding(16)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
    }

    private var navigatingCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: navigator.isOffRoute ? "exclamationmark.triangle.fill" : "location.north.line.fill")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(navigator.isOffRoute ? VColor.warn : VColor.success)
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 3) {
                    Text(navigator.instruction)
                        .font(.system(size: 19, weight: .heavy))
                        .contentTransition(.opacity)
                    Text("\(Int(navigator.remaining.rounded())) m to your seat · about \(max(1, Int((navigator.remaining / 75).rounded(.up)))) min · from \(navigator.startGateName)")
                        .font(.system(size: 12.5))
                        .opacity(0.75)
                }
            }

            ARMiniMap(zones: navigator.zones, path: navigator.navPath, target: navigator.targetZoneID, user: navigator.userPoint)
                .frame(height: 150)

            if showAlign {
                VStack(alignment: .leading, spacing: 4) {
                    Text("If the arrows point the wrong way, rotate them to match the real walkway: \(Int(navigator.headingOffset))°")
                        .font(.system(size: 12))
                        .opacity(0.8)
                    Slider(value: Bindable(navigator).headingOffset, in: -60...60, step: 1)
                        .tint(VColor.success)
                }
            }

            HStack(spacing: 8) {
                Button {
                    withAnimation {
                        showAlign.toggle()
                    }
                } label: {
                    Label(showAlign ? "Done Aligning" : "Align Arrows", systemImage: "dial.medium")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(.white.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
                Button {
                    navigator.recalibrate()
                } label: {
                    Label("Restart at Gate", systemImage: "qrcode.viewfinder")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(.white.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .foregroundStyle(.white)
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
    }

    private var arrivedCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 64, height: 64)
                .background(VColor.success, in: Circle())
            Text("You've arrived!")
                .font(.system(size: 22, weight: .heavy))
            Text("\(navigator.seatLabel) — enjoy the show.")
                .font(.system(size: 14))
                .opacity(0.8)
            Button("Done") {
                dismiss()
            }
            .buttonStyle(FilledActionStyle(fill: .white, foreground: .black))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .padding(20)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
    }

    private var startGateID: String? {
        appState.pass(id: passID)?.gatePinId?.uuidString
    }

    private func configure() {
        guard let pass = appState.pass(id: passID) else {
            setupError = "This pass couldn't be found."
            return
        }
        guard let blueprint = appState.blueprint(for: pass.eventId) else {
            setupError = "The organizer hasn't mapped this venue in 3D yet, so there's no indoor route to follow."
            return
        }
        guard let zone = VenueRouter.targetZone(for: pass, in: blueprint) else {
            setupError = "Your section (\(pass.section)) isn't linked to a block on the venue map yet."
            return
        }
        let projection = LocalProjection(origin: blueprint.origin.coordinate)
        var gates = appState.pins(for: pass.eventId, kind: .gate).map {
            GateAnchor(id: $0.id.uuidString, name: $0.name, point: projection.point($0.point.coordinate))
        }
        if let assigned = pass.gatePinId?.uuidString, let index = gates.firstIndex(where: { $0.id == assigned }) {
            gates.insert(gates.remove(at: index), at: 0)
        }
        guard !gates.isEmpty else {
            setupError = "No gates are pinned for this event yet."
            return
        }
        navigator.configure(blueprint: blueprint, pass: pass, zone: zone, gates: gates)
    }
}

struct GatePosterButton: View {
    let event: Event
    let gates: [VenuePin]
    @State private var url: URL?

    var body: some View {
        Group {
            if let url {
                ShareLink(item: url) {
                    Label("Print AR Gate Posters (\(gates.count))", systemImage: "qrcode")
                }
                .buttonStyle(.vSecondary)
            } else {
                ProgressView()
            }
        }
        .task(id: gates.map(\.id)) {
            url = GatePosterExporter.pdf(event: event, gates: gates)
        }
    }
}

@MainActor
enum GatePosterExporter {
    static func pdf(event: Event, gates: [VenuePin]) -> URL? {
        guard !gates.isEmpty else { return nil }
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        let data = UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            for gate in gates {
                context.beginPage()
                context.cgContext.interpolationQuality = .none
                draw("VANTAGE · AR START POINT", y: 70, size: 16, weight: .heavy, color: UIColor(hex: 0x5B7CFF), width: page.width)
                draw(gate.name, y: 105, size: 40, weight: .heavy, color: .black, width: page.width)
                draw(event.name + " · " + event.venueName, y: 165, size: 16, weight: .semibold, color: .darkGray, width: page.width)
                if let qr = QRCodeGenerator.image(for: "vantage://anchor/\(gate.id.uuidString)", scale: 14) {
                    qr.draw(in: CGRect(x: (page.width - 340) / 2, y: 220, width: 340, height: 340))
                }
                draw("1. Open your pass in the Vantage app", y: 600, size: 17, weight: .semibold, color: .black, width: page.width)
                draw("2. Tap  AR Walk to My Seat", y: 630, size: 17, weight: .semibold, color: .black, width: page.width)
                draw("3. Point your camera at this code and follow the arrows", y: 660, size: 17, weight: .semibold, color: .black, width: page.width)
                draw("Mount at eye level, facing into the venue.", y: 740, size: 12, weight: .regular, color: .gray, width: page.width)
            }
        }
        let cleaned = event.name.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Vantage-\(cleaned)-AR-Gate-Posters.pdf")
        do {
            try data.write(to: url)
            return url
        } catch {
            return nil
        }
    }

    private static func draw(_ text: String, y: CGFloat, size: CGFloat, weight: UIFont.Weight, color: UIColor, width: CGFloat) {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        (text as NSString).draw(
            in: CGRect(x: 30, y: y, width: width - 60, height: size * 1.6),
            withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .paragraphStyle: style]
        )
    }
}
