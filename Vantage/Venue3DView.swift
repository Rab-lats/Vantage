import SwiftUI
import SceneKit
import MapKit
import UIKit

struct VenueMarker {
    let name: String
    let point: BlueprintPoint
    let kind: PinKind
}

struct PhotoMarker {
    let id: UUID
    let point: BlueprintPoint
    let height: Double
    let isSphere: Bool
}

struct VenueHighlight {
    let zoneID: UUID
    let route: VenueRoute
    let seatLabel: String
}

struct BuiltVenue {
    let scene: SCNScene
    let minPoint: BlueprintPoint
    let maxPoint: BlueprintPoint
    let ground: SCNNode
    let seatFocus: SCNVector3?
    let gateFocus: SCNVector3?
    let center: SCNVector3
}

@MainActor
enum VenueSceneBuilder {
    static func scenePoint(_ point: BlueprintPoint, height: Double = 0) -> SCNVector3 {
        SCNVector3(Float(point.x), Float(height), Float(-point.y))
    }

    static func build(blueprint: VenueBlueprint, markers: [VenueMarker], highlight: VenueHighlight?, photoMarkers: [PhotoMarker] = []) -> BuiltVenue {
        let scene = SCNScene()
        scene.background.contents = UIColor(hex: 0x0E0F14)

        var allPoints = blueprint.zones.flatMap(\.polygon) + blueprint.paths.flatMap(\.points) + markers.map(\.point)
        if allPoints.isEmpty {
            allPoints = [BlueprintPoint(x: -40, y: -40), BlueprintPoint(x: 40, y: 40)]
        }
        let margin = 25.0
        let minPoint = BlueprintPoint(x: (allPoints.map(\.x).min() ?? 0) - margin, y: (allPoints.map(\.y).min() ?? 0) - margin)
        let maxPoint = BlueprintPoint(x: (allPoints.map(\.x).max() ?? 0) + margin, y: (allPoints.map(\.y).max() ?? 0) + margin)
        let width = maxPoint.x - minPoint.x
        let depth = maxPoint.y - minPoint.y
        let size = max(width, depth)
        let center = BlueprintPoint(x: (minPoint.x + maxPoint.x) / 2, y: (minPoint.y + maxPoint.y) / 2)
        let labelSize = CGFloat(max(1.6, size / 55))

        let groundPlane = SCNPlane(width: CGFloat(width), height: CGFloat(depth))
        let groundMaterial = SCNMaterial()
        groundMaterial.diffuse.contents = UIColor(hex: 0x1D2A22)
        groundMaterial.isDoubleSided = true
        groundPlane.materials = [groundMaterial]
        let ground = SCNNode(geometry: groundPlane)
        ground.name = "ground"
        ground.eulerAngles.x = -.pi / 2
        ground.position = scenePoint(center, height: -0.02)
        scene.rootNode.addChildNode(ground)

        let stage = blueprint.stageCenter
        for zone in blueprint.zones where zone.polygon.count > 2 {
            let isTarget = zone.id == highlight?.zoneID
            switch zone.kind {
            case .stage:
                scene.rootNode.addChildNode(extrude(zone.polygon, height: max(0.3, zone.rise), base: 0, color: UIColor(hex: 0x3A3A44)))
                let label = textNode(zone.name.uppercased(), size: labelSize, color: .white)
                label.position = scenePoint(zone.polygon.centroid, height: max(0.3, zone.rise) + Double(labelSize))
                scene.rootNode.addChildNode(label)
            case .block:
                let color = isTarget ? UIColor(hex: 0x5B7CFF) : UIColor(hex: 0x6E6E7A)
                scene.rootNode.addChildNode(steppedBlock(zone, stage: stage, color: color))
                if isTarget {
                    let glow = extrude(zone.polygon, height: max(0.6, zone.rise + 0.4), base: 0, color: UIColor(hex: 0x8A5BFF, alpha: 0.35))
                    glow.runAction(.repeatForever(.sequence([.fadeOpacity(to: 0.15, duration: 0.9), .fadeOpacity(to: 0.6, duration: 0.9)])))
                    scene.rootNode.addChildNode(glow)
                }
                let label = textNode(zone.name, size: labelSize * (isTarget ? 1.25 : 0.9), color: isTarget ? UIColor(hex: 0xBFCBFF) : UIColor(white: 0.85, alpha: 1))
                label.position = scenePoint(zone.polygon.centroid, height: zone.rise + Double(labelSize) * 1.4)
                scene.rootNode.addChildNode(label)
            }
        }

        for path in blueprint.paths where path.points.count > 1 {
            var points = path.points
            if path.isClosed, let first = points.first {
                points.append(first)
            }
            for (a, b) in zip(points, points.dropFirst()) {
                if let segment = segment(from: scenePoint(a, height: 0.12), to: scenePoint(b, height: 0.12), radius: 0.45, color: UIColor(white: 0.82, alpha: 0.75), glowing: false) {
                    scene.rootNode.addChildNode(segment)
                }
            }
        }

        var gateFocus: SCNVector3?
        for marker in markers {
            let color = UIColor(hex: marker.kind.colorHex)
            let post: SCNNode
            switch marker.kind {
            case .gate:
                let arch = SCNNode()
                for offset in [-2.0, 2.0] {
                    let pillar = SCNNode(geometry: coloredGeometry(SCNBox(width: 0.6, height: 4, length: 0.6, chamferRadius: 0.1), color: color))
                    pillar.position = SCNVector3(Float(offset), 2, 0)
                    arch.addChildNode(pillar)
                }
                let beam = SCNNode(geometry: coloredGeometry(SCNBox(width: 4.6, height: 0.6, length: 0.6, chamferRadius: 0.1), color: color))
                beam.position = SCNVector3(0, 4.2, 0)
                arch.addChildNode(beam)
                post = arch
            case .parking:
                let pad = SCNNode(geometry: coloredGeometry(SCNBox(width: 6, height: 0.3, length: 6, chamferRadius: 0.4), color: color))
                pad.position = SCNVector3(0, 0.15, 0)
                let wrapper = SCNNode()
                wrapper.addChildNode(pad)
                let letter = textNode("P", size: 3, color: .white)
                letter.position = SCNVector3(0, 1.2, 0)
                wrapper.addChildNode(letter)
                post = wrapper
            }
            post.position = scenePoint(marker.point)
            scene.rootNode.addChildNode(post)
            let label = textNode(marker.name, size: labelSize * 0.85, color: color)
            label.position = scenePoint(marker.point, height: 6)
            scene.rootNode.addChildNode(label)
        }

        let photoColor = UIColor(hex: 0xFF9F0A)
        for marker in photoMarkers {
            let holder = SCNNode()
            holder.name = "photo:\(marker.id.uuidString)"
            let ball = SCNNode(geometry: glowingGeometry(SCNSphere(radius: 1.4), color: photoColor))
            holder.addChildNode(ball)
            let ring = SCNNode(geometry: glowingGeometry(SCNTorus(ringRadius: 2.1, pipeRadius: 0.12), color: photoColor.withAlphaComponent(0.7)))
            ring.eulerAngles.x = .pi / 2
            ring.constraints = [SCNBillboardConstraint()]
            holder.addChildNode(ring)
            let label = textNode(marker.isSphere ? "360°" : "PHOTO", size: labelSize * 0.8, color: photoColor)
            label.position = SCNVector3(0, 2.4, 0)
            holder.addChildNode(label)
            holder.position = scenePoint(marker.point, height: marker.height)
            holder.runAction(.repeatForever(.sequence([.moveBy(x: 0, y: 0.8, z: 0, duration: 1), .moveBy(x: 0, y: -0.8, z: 0, duration: 1)])))
            scene.rootNode.addChildNode(holder)
        }

        var seatFocus: SCNVector3?
        if let highlight {
            let route = highlight.route
            var points3D = route.points.map { scenePoint($0, height: 0.4) }
            points3D.append(scenePoint(route.seat, height: route.seatHeight + 0.6))
            gateFocus = points3D.first
            for (a, b) in zip(points3D, points3D.dropFirst()) {
                if let segment = segment(from: a, to: b, radius: 0.55, color: UIColor(hex: 0x34C759), glowing: true) {
                    scene.rootNode.addChildNode(segment)
                }
            }

            let seatPoint = scenePoint(route.seat, height: route.seatHeight + 0.6)
            seatFocus = seatPoint
            let seatNode = SCNNode(geometry: glowingGeometry(SCNSphere(radius: 0.9), color: UIColor(hex: 0xFFD60A)))
            seatNode.position = seatPoint
            seatNode.runAction(.repeatForever(.sequence([.scale(to: 1.35, duration: 0.7), .scale(to: 1, duration: 0.7)])))
            scene.rootNode.addChildNode(seatNode)

            let beacon = SCNNode(geometry: glowingGeometry(SCNCylinder(radius: 0.12, height: 10), color: UIColor(hex: 0xFFD60A, alpha: 0.7)))
            beacon.position = SCNVector3(seatPoint.x, seatPoint.y + 5, seatPoint.z)
            scene.rootNode.addChildNode(beacon)

            let seatLabel = textNode(highlight.seatLabel, size: labelSize * 1.1, color: UIColor(hex: 0xFFD60A))
            seatLabel.position = SCNVector3(seatPoint.x, seatPoint.y + 11, seatPoint.z)
            scene.rootNode.addChildNode(seatLabel)

            if let first = points3D.first {
                let walker = SCNNode(geometry: glowingGeometry(SCNSphere(radius: 0.8), color: UIColor(hex: 0x34C759)))
                walker.position = first
                let total = zip(points3D, points3D.dropFirst()).reduce(Float(0)) { $0 + distance($1.0, $1.1) }
                let speed = max(total / 7, 1)
                var actions: [SCNAction] = [.move(to: first, duration: 0)]
                var previous = first
                for point in points3D.dropFirst() {
                    actions.append(.move(to: point, duration: TimeInterval(distance(previous, point) / speed)))
                    previous = point
                }
                actions.append(.wait(duration: 1))
                walker.runAction(.repeatForever(.sequence(actions)))
                scene.rootNode.addChildNode(walker)
            }
        }

        let user = SCNNode(geometry: glowingGeometry(SCNSphere(radius: 1.1), color: UIColor(hex: 0x0A84FF)))
        user.name = "user"
        user.isHidden = true
        let halo = SCNNode(geometry: glowingGeometry(SCNTorus(ringRadius: 2.2, pipeRadius: 0.15), color: UIColor(hex: 0x0A84FF, alpha: 0.6)))
        halo.runAction(.repeatForever(.sequence([.scale(to: 1.8, duration: 1), .scale(to: 1, duration: 0)])))
        user.addChildNode(halo)
        scene.rootNode.addChildNode(user)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 550
        scene.rootNode.addChildNode(ambient)

        let sun = SCNNode()
        sun.light = SCNLight()
        sun.light?.type = .directional
        sun.light?.intensity = 950
        sun.light?.castsShadow = true
        sun.light?.shadowRadius = 4
        sun.light?.shadowColor = UIColor(white: 0, alpha: 0.45)
        sun.eulerAngles = SCNVector3(-Float.pi / 3, Float.pi / 6, 0)
        scene.rootNode.addChildNode(sun)

        let centerPoint = scenePoint(center)
        let camera = SCNNode()
        camera.name = "camera"
        camera.camera = SCNCamera()
        camera.camera?.zFar = Double(size * 12)
        camera.camera?.zNear = 0.5
        camera.camera?.fieldOfView = 50
        camera.position = SCNVector3(centerPoint.x + Float(size * 0.35), Float(size * 0.6), centerPoint.z + Float(size * 0.7))
        camera.look(at: centerPoint)
        scene.rootNode.addChildNode(camera)

        return BuiltVenue(scene: scene, minPoint: minPoint, maxPoint: maxPoint, ground: ground, seatFocus: seatFocus, gateFocus: gateFocus, center: centerPoint)
    }

    static func applySatellite(to built: BuiltVenue, projection: LocalProjection) async {
        let width = built.maxPoint.x - built.minPoint.x
        let depth = built.maxPoint.y - built.minPoint.y
        guard width > 0, depth > 0 else { return }
        let center = projection.coordinate(BlueprintPoint(x: (built.minPoint.x + built.maxPoint.x) / 2, y: (built.minPoint.y + built.maxPoint.y) / 2))
        let options = MKMapSnapshotter.Options()
        options.region = MKCoordinateRegion(center: center, latitudinalMeters: depth, longitudinalMeters: width)
        let longest = 1400.0
        options.size = width >= depth
            ? CGSize(width: longest, height: longest * depth / width)
            : CGSize(width: longest * width / depth, height: longest)
        options.preferredConfiguration = MKImageryMapConfiguration()
        do {
            let snapshot = try await MKMapSnapshotter(options: options).start()
            built.ground.geometry?.firstMaterial?.diffuse.contents = snapshot.image
        } catch {
            return
        }
    }

    static func extrude(_ polygon: [BlueprintPoint], height: Double, base: Double, color: UIColor) -> SCNNode {
        let path = UIBezierPath()
        path.move(to: CGPoint(x: polygon[0].x, y: polygon[0].y))
        for point in polygon.dropFirst() {
            path.addLine(to: CGPoint(x: point.x, y: point.y))
        }
        path.close()
        path.flatness = 0.1
        let shape = SCNShape(path: path, extrusionDepth: CGFloat(height))
        let material = SCNMaterial()
        material.diffuse.contents = color
        material.isDoubleSided = true
        material.transparency = color.cgColor.alpha
        shape.materials = [material]
        let node = SCNNode(geometry: shape)
        node.eulerAngles.x = -.pi / 2
        node.position = SCNVector3(0, Float(base + height / 2), 0)
        return node
    }

    static func steppedBlock(_ zone: BlueprintZone, stage: BlueprintPoint, color: UIColor) -> SCNNode {
        let group = SCNNode()
        guard zone.rise > 0.6 else {
            group.addChildNode(extrude(zone.polygon, height: max(0.25, zone.rise), base: 0, color: color))
            return group
        }
        let steps = max(2, min(zone.tiers, 6))
        let pivot = zone.polygon.max { $0.distance(to: stage) < $1.distance(to: stage) } ?? zone.polygon.centroid
        let stepHeight = zone.rise / Double(steps)
        for step in 0..<steps {
            let scale = 1.0 - Double(step) / Double(steps) * 0.85
            let polygon = zone.polygon.map { pivot + ($0 - pivot) * scale }
            let shade = 1.0 - CGFloat(step) * 0.05
            var red: CGFloat = 0
            var green: CGFloat = 0
            var blue: CGFloat = 0
            var alpha: CGFloat = 0
            color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
            let tinted = UIColor(red: red * shade, green: green * shade, blue: blue * shade, alpha: alpha)
            group.addChildNode(extrude(polygon, height: stepHeight, base: Double(step) * stepHeight, color: tinted))
        }
        return group
    }

    static func segment(from start: SCNVector3, to end: SCNVector3, radius: CGFloat, color: UIColor, glowing: Bool) -> SCNNode? {
        let length = distance(start, end)
        guard length > 0.05 else { return nil }
        let cylinder = SCNCylinder(radius: radius, height: CGFloat(length))
        let node = SCNNode(geometry: glowing ? glowingGeometry(cylinder, color: color) : coloredGeometry(cylinder, color: color))
        node.position = SCNVector3((start.x + end.x) / 2, (start.y + end.y) / 2, (start.z + end.z) / 2)
        node.look(at: end, up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 1, 0))
        return node
    }

    static func textNode(_ text: String, size: CGFloat, color: UIColor) -> SCNNode {
        let geometry = SCNText(string: text, extrusionDepth: 0.05)
        geometry.font = UIFont.systemFont(ofSize: size, weight: .bold)
        geometry.flatness = 0.05
        let material = SCNMaterial()
        material.diffuse.contents = color
        material.emission.contents = color
        material.lightingModel = .constant
        geometry.materials = [material]
        let textNode = SCNNode(geometry: geometry)
        let (minBound, maxBound) = textNode.boundingBox
        textNode.pivot = SCNMatrix4MakeTranslation((maxBound.x + minBound.x) / 2, minBound.y, 0)
        let holder = SCNNode()
        holder.addChildNode(textNode)
        holder.constraints = [SCNBillboardConstraint()]
        return holder
    }

    static func coloredGeometry(_ geometry: SCNGeometry, color: UIColor) -> SCNGeometry {
        let material = SCNMaterial()
        material.diffuse.contents = color
        material.transparency = color.cgColor.alpha
        geometry.materials = [material]
        return geometry
    }

    static func glowingGeometry(_ geometry: SCNGeometry, color: UIColor) -> SCNGeometry {
        let material = SCNMaterial()
        material.diffuse.contents = color
        material.emission.contents = color
        material.lightingModel = .constant
        material.transparency = color.cgColor.alpha
        geometry.materials = [material]
        return geometry
    }

    static func distance(_ a: SCNVector3, _ b: SCNVector3) -> Float {
        let dx = a.x - b.x
        let dy = a.y - b.y
        let dz = a.z - b.z
        return (dx * dx + dy * dy + dz * dz).squareRoot()
    }
}

struct SceneKitView: UIViewRepresentable {
    let scene: SCNScene
    var userPosition: SCNVector3?
    var focus: SCNVector3?
    var focusToken: Int
    var onPhotoTap: ((UUID) -> Void)? = nil

    final class Coordinator: NSObject {
        var lastToken = 0
        var onPhotoTap: ((UUID) -> Void)?

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view as? SCNView else { return }
            let location = gesture.location(in: view)
            let results = view.hitTest(location, options: [SCNHitTestOption.searchMode: SCNHitTestSearchMode.all.rawValue])
            for result in results {
                var node: SCNNode? = result.node
                while let current = node {
                    if let name = current.name, name.hasPrefix("photo:"), let id = UUID(uuidString: String(name.dropFirst(6))) {
                        onPhotoTap?(id)
                        return
                    }
                    node = current.parent
                }
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.backgroundColor = UIColor(hex: 0x0E0F14)
        view.antialiasingMode = .multisampling4X
        view.allowsCameraControl = true
        view.defaultCameraController.interactionMode = .orbitTurntable
        view.defaultCameraController.inertiaEnabled = true
        view.defaultCameraController.maximumVerticalAngle = 88
        view.defaultCameraController.minimumVerticalAngle = 5
        attach(scene, to: view)
        view.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:))))
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        context.coordinator.onPhotoTap = onPhotoTap
        if view.scene !== scene {
            attach(scene, to: view)
        }
        if let user = scene.rootNode.childNode(withName: "user", recursively: false) {
            if let userPosition {
                user.isHidden = false
                SCNTransaction.begin()
                SCNTransaction.animationDuration = 0.6
                user.position = userPosition
                SCNTransaction.commit()
            } else {
                user.isHidden = true
            }
        }
        if focusToken != context.coordinator.lastToken, let focus, let camera = view.pointOfView {
            context.coordinator.lastToken = focusToken
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 1.2
            SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            camera.position = SCNVector3(focus.x + 16, focus.y + 22, focus.z + 26)
            camera.look(at: focus)
            SCNTransaction.commit()
            view.defaultCameraController.target = focus
        }
    }

    private func attach(_ scene: SCNScene, to view: SCNView) {
        view.scene = scene
        if let camera = scene.rootNode.childNode(withName: "camera", recursively: false) {
            view.pointOfView = camera
        }
    }
}

struct VenueGuideView: View {
    @Environment(AppState.self) private var appState
    @Environment(LocationManager.self) private var locationManager
    @Environment(\.dismiss) private var dismiss

    let eventID: UUID
    var passID: UUID?
    var previewBlueprint: VenueBlueprint?

    @State private var built: BuiltVenue?
    @State private var route: VenueRoute?
    @State private var focus: SCNVector3?
    @State private var focusToken = 0
    @State private var showSteps = true
    @State private var viewerPhoto: VenuePhoto?

    private var blueprint: VenueBlueprint? {
        previewBlueprint ?? appState.blueprint(for: eventID)
    }

    private var pass: Pass? {
        passID.flatMap { appState.pass(id: $0) }
    }

    private var rebuildKey: String {
        let stamp = blueprint?.updatedAt.timeIntervalSince1970 ?? 0
        let photos = appState.venuePhotos(for: eventID).map(\.id.uuidString).joined(separator: ",")
        return "\(stamp)|\(photos)"
    }

    private var myBlockPhoto: VenuePhoto? {
        guard let pass, let blueprint, let zone = VenueRouter.targetZone(for: pass, in: blueprint) else { return nil }
        return appState.venuePhotos(for: eventID).first { $0.anchorId == zone.id.uuidString }
    }

    private var myGatePhoto: VenuePhoto? {
        guard let gateID = pass?.gatePinId?.uuidString else { return nil }
        return appState.venuePhotos(for: eventID).first { $0.anchorId == gateID }
    }

    private var userScenePosition: SCNVector3? {
        guard let blueprint, let built, let location = locationManager.location else { return nil }
        let point = LocalProjection(origin: blueprint.origin.coordinate).point(location.coordinate)
        let slack = 150.0
        guard point.x > built.minPoint.x - slack, point.x < built.maxPoint.x + slack,
              point.y > built.minPoint.y - slack, point.y < built.maxPoint.y + slack else { return nil }
        return VenueSceneBuilder.scenePoint(point, height: 1.2)
    }

    var body: some View {
        ZStack {
            Color(hex: 0x0E0F14).ignoresSafeArea()

            if let built {
                SceneKitView(scene: built.scene, userPosition: userScenePosition, focus: focus, focusToken: focusToken) { id in
                    viewerPhoto = appState.venuePhotos.first { $0.id == id }
                }
                    .ignoresSafeArea()
            } else if blueprint == nil {
                ContentUnavailableView(
                    "3D Venue Not Mapped Yet",
                    systemImage: "cube.transparent",
                    description: Text("The organizer hasn't built the 3D layout for this venue. Use Locate My Seat for now.")
                )
                .environment(\.colorScheme, .dark)
            } else {
                ProgressView()
                    .tint(.white)
            }

            VStack(spacing: 0) {
                topBar
                Spacer()
                if built != nil {
                    bottomCard
                }
            }
        }
        .task(id: rebuildKey) {
            await rebuild()
        }
        .fullScreenCover(item: $viewerPhoto) { photo in
            VenuePhotoViewer(photo: photo)
                .id(photo.id)
                .toastHost()
        }
        .onAppear {
            if locationManager.isAuthorized {
                locationManager.requestPermission()
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            CircleIconButton(systemName: "xmark", onDark: true) {
                dismiss()
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(pass == nil ? "3D Venue Preview" : "3D Seat Guide")
                    .font(.system(size: 16, weight: .bold))
                Text(appState.event(id: eventID)?.venueName ?? "")
                    .font(.system(size: 12))
                    .opacity(0.7)
            }
            .foregroundStyle(.white)
            Spacer()
            if userScenePosition != nil {
                Label("Live", systemImage: "location.fill")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color(hex: 0x0A84FF), in: Capsule())
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var bottomCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let pass, let route {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(pass.section) · Row \(pass.row) · Seat \(pass.seat)")
                            .font(.system(size: 16, weight: .heavy))
                        Text("\(Int(route.walkMeters.rounded())) m from \(appState.pin(id: pass.gatePinId)?.name ?? "the gate") · about \(max(1, Int((route.walkMeters / 75).rounded(.up)))) min")
                            .font(.system(size: 12.5))
                            .opacity(0.75)
                    }
                    Spacer()
                    Button {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            showSteps.toggle()
                        }
                    } label: {
                        Image(systemName: showSteps ? "chevron.down" : "chevron.up")
                            .font(.system(size: 13, weight: .bold))
                            .frame(width: 30, height: 30)
                            .background(.white.opacity(0.15), in: Circle())
                    }
                    .buttonStyle(.plain)
                }
                if showSteps {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(route.steps.enumerated()), id: \.offset) { index, step in
                            HStack(alignment: .top, spacing: 10) {
                                Text("\(index + 1)")
                                    .font(.system(size: 11, weight: .heavy))
                                    .frame(width: 20, height: 20)
                                    .background(index == route.steps.count - 1 ? Color(hex: 0xFFD60A) : Color(hex: 0x34C759), in: Circle())
                                    .foregroundStyle(.black)
                                Text(step)
                                    .font(.system(size: 13))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .transition(.opacity)
                }
            } else if pass != nil {
                Text("Your section isn't linked to a block on this map yet. Ask the organizer to link it in the 3D Venue Builder.")
                    .font(.system(size: 13))
            } else {
                Text("Drag to orbit · pinch to zoom · tap orange markers for 360° views")
                    .font(.system(size: 13))
                    .opacity(0.8)
            }

            if myBlockPhoto != nil || myGatePhoto != nil {
                HStack(spacing: 8) {
                    if let photo = myBlockPhoto {
                        photoButton(photo.format == .sphere ? "360° from my block" : "View from my block", photo: photo)
                    }
                    if let photo = myGatePhoto {
                        photoButton(photo.format == .sphere ? "360° at my gate" : "My gate", photo: photo)
                    }
                }
            }

            HStack(spacing: 8) {
                if let seatFocus = built?.seatFocus {
                    focusButton("My Seat", icon: "chair.fill", target: seatFocus)
                }
                if let gateFocus = built?.gateFocus {
                    focusButton("Gate", icon: "door.left.hand.open", target: gateFocus)
                }
                if let user = userScenePosition {
                    focusButton("Me", icon: "location.fill", target: user)
                }
                if let center = built?.center {
                    focusButton("Overview", icon: "view.3d", target: SCNVector3(center.x, center.y + 30, center.z))
                }
            }
        }
        .foregroundStyle(.white)
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .environment(\.colorScheme, .dark)
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
    }

    private func photoButton(_ title: String, photo: VenuePhoto) -> some View {
        Button {
            viewerPhoto = photo
        } label: {
            Label(title, systemImage: photo.format == .sphere ? "globe" : "photo")
                .font(.system(size: 12.5, weight: .bold))
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity)
                .foregroundStyle(.black)
                .background(Color(hex: 0xFF9F0A), in: Capsule())
        }
        .buttonStyle(PressableStyle(scale: 0.95))
    }

    private func focusButton(_ title: String, icon: String, target: SCNVector3) -> some View {
        Button {
            focus = target
            focusToken += 1
        } label: {
            Label(title, systemImage: icon)
                .font(.system(size: 12.5, weight: .semibold))
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
                .background(.white.opacity(0.14), in: Capsule())
        }
        .buttonStyle(PressableStyle(scale: 0.95))
    }

    private func rebuild() async {
        guard let blueprint, let event = appState.event(id: eventID) else {
            built = nil
            return
        }
        let projection = LocalProjection(origin: blueprint.origin.coordinate)
        let markers = appState.pins(for: event.id).map {
            VenueMarker(name: $0.name, point: projection.point($0.point.coordinate), kind: $0.kind)
        }

        var highlight: VenueHighlight?
        route = nil
        if let pass, let zone = VenueRouter.targetZone(for: pass, in: blueprint) {
            let gate = appState.pin(id: pass.gatePinId)
            let start = gate.map { projection.point($0.point.coordinate) }
                ?? BlueprintPoint(x: 0, y: (blueprint.zones.flatMap(\.polygon).map(\.y).min() ?? 0) - 15)
            let computed = VenueRouter.route(from: start, startName: gate?.name ?? "the main entrance", to: zone, pass: pass, blueprint: blueprint)
            route = computed
            highlight = VenueHighlight(zoneID: zone.id, route: computed, seatLabel: "ROW \(pass.row) · SEAT \(pass.seat)")
        }

        var anchorCounts: [String: Int] = [:]
        let photoMarkers: [PhotoMarker] = appState.venuePhotos(for: event.id).compactMap { photo in
            guard let anchorId = photo.anchorId else { return nil }
            let base: (BlueprintPoint, Double)?
            switch photo.anchorType {
            case .pin:
                base = appState.pins.first { $0.id.uuidString == anchorId }.map { (projection.point($0.point.coordinate), 8.0) }
            case .zone:
                base = blueprint.zones.first { $0.id.uuidString == anchorId }.map { ($0.polygon.centroid, $0.rise + 5) }
            case .venue:
                base = nil
            }
            guard let base else { return nil }
            let index = anchorCounts[anchorId, default: 0]
            anchorCounts[anchorId] = index + 1
            return PhotoMarker(id: photo.id, point: base.0 + BlueprintPoint(x: Double(index) * 3.5, y: 0), height: base.1, isSphere: photo.format == .sphere)
        }

        let result = VenueSceneBuilder.build(blueprint: blueprint, markers: markers, highlight: highlight, photoMarkers: photoMarkers)
        built = result
        if let seatFocus = result.seatFocus {
            try? await Task.sleep(for: .milliseconds(600))
            focus = seatFocus
            focusToken += 1
        }
        await VenueSceneBuilder.applySatellite(to: result, projection: projection)
    }
}
