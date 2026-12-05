import SwiftUI
import SceneKit
import CoreMotion
import PhotosUI
import UIKit
import simd

enum PhotoAnchorType: String, Codable {
    case pin
    case zone
    case venue
}

enum PhotoFormat: String, Codable {
    case sphere
    case panorama
    case flat

    var title: String {
        switch self {
        case .sphere:
            return "360°"
        case .panorama:
            return "Panorama"
        case .flat:
            return "Photo"
        }
    }

    var badge: String {
        switch self {
        case .sphere:
            return "360°"
        case .panorama:
            return "PANO"
        case .flat:
            return ""
        }
    }

    static func detect(width: CGFloat, height: CGFloat) -> PhotoFormat {
        guard height > 0 else { return .flat }
        let ratio = width / height
        if ratio >= 1.85 && ratio <= 2.15 {
            return .sphere
        }
        if ratio > 2.15 {
            return .panorama
        }
        return .flat
    }
}

struct VenuePhoto: Identifiable, Codable, Hashable {
    var id = UUID()
    var eventId: UUID
    var anchorType: PhotoAnchorType
    var anchorId: String?
    var anchorName: String
    var category: PhotoCategory
    var format: PhotoFormat
    var caption: String
    var authorUid: String
    var authorName: String
    var isOrganizer: Bool
    var width: Int
    var height: Int
    var thumbnail: Data
    var createdAt: Date
}

struct VenuePhotoBlob: Codable {
    var authorUid: String
    var data: Data
}

struct PhotoAnchorOption: Identifiable, Hashable {
    let id: String
    let type: PhotoAnchorType
    let anchorId: String?
    let name: String
    let category: PhotoCategory
    let icon: String
}

struct PreparedPhoto: Sendable {
    let full: Data
    let thumbnail: Data
    let width: Int
    let height: Int
    let format: PhotoFormat
}

enum PhotoPrep {
    static let maxBytes = 700_000

    static func prepare(_ data: Data) -> PreparedPhoto? {
        guard let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
        let format = PhotoFormat.detect(width: image.size.width, height: image.size.height)
        var target = fit(image.size, maxSide: format == .flat ? 1600 : 3072)
        var quality: CGFloat = 0.72
        var output: Data?
        var finalSize = target
        for _ in 0..<10 {
            let resized = render(image, size: target)
            if let jpeg = resized.jpegData(compressionQuality: quality), jpeg.count <= maxBytes {
                output = jpeg
                finalSize = target
                break
            }
            if quality > 0.45 {
                quality -= 0.1
            } else {
                target = CGSize(width: (target.width * 0.8).rounded(), height: (target.height * 0.8).rounded())
            }
        }
        guard let output else { return nil }
        let thumbSize = fit(image.size, maxSide: 420)
        guard let thumb = render(image, size: thumbSize).jpegData(compressionQuality: 0.6) else { return nil }
        return PreparedPhoto(full: output, thumbnail: thumb, width: Int(finalSize.width), height: Int(finalSize.height), format: format)
    }

    static func fit(_ size: CGSize, maxSide: CGFloat) -> CGSize {
        let longest = max(size.width, size.height)
        let scale = longest > maxSide ? maxSide / longest : 1
        return CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
    }

    static func render(_ image: UIImage, size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

enum SamplePanorama {
    static func render(title: String, subtitle: String, accent: UIColor, isGate: Bool) -> UIImage {
        let size = CGSize(width: 2048, height: 1024)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            let space = CGColorSpaceCreateDeviceRGB()
            if let sky = CGGradient(colorsSpace: space, colors: [UIColor(hex: 0x0B1026).cgColor, UIColor(hex: 0x2B3A67).cgColor, UIColor(hex: 0x6A5A8C).cgColor] as CFArray, locations: [0, 0.75, 1]) {
                cg.drawLinearGradient(sky, start: .zero, end: CGPoint(x: 0, y: 512), options: [])
            }
            if let ground = CGGradient(colorsSpace: space, colors: [UIColor(hex: 0x1F3A2A).cgColor, UIColor(hex: 0x0D1A12).cgColor] as CFArray, locations: [0, 1]) {
                cg.drawLinearGradient(ground, start: CGPoint(x: 0, y: 512), end: CGPoint(x: 0, y: 1024), options: [])
            }

            UIColor.white.withAlphaComponent(0.6).setFill()
            for index in 0..<240 {
                let x = CGFloat((index * 7919) % 2048)
                let y = CGFloat((index * 104_729) % 430)
                cg.fillEllipse(in: CGRect(x: x, y: y, width: 3, height: 3))
            }

            UIColor.white.withAlphaComponent(0.12).setStroke()
            cg.setLineWidth(2)
            for column in stride(from: 0, through: 2048, by: 128) {
                cg.move(to: CGPoint(x: column, y: 512))
                cg.addLine(to: CGPoint(x: column, y: 1024))
            }
            cg.strokePath()

            UIColor.white.withAlphaComponent(0.25).setStroke()
            cg.setLineWidth(4)
            cg.setLineDash(phase: 0, lengths: [18, 14])
            for row in 0..<6 {
                let y = CGFloat(600 + row * 60)
                cg.move(to: CGPoint(x: 0, y: y))
                cg.addLine(to: CGPoint(x: 2048, y: y))
            }
            cg.strokePath()
            cg.setLineDash(phase: 0, lengths: [])

            accent.withAlphaComponent(0.85).setStroke()
            cg.setLineWidth(4)
            cg.move(to: CGPoint(x: 0, y: 512))
            cg.addLine(to: CGPoint(x: 2048, y: 512))
            cg.strokePath()

            if isGate {
                accent.setFill()
                cg.fill(CGRect(x: 934, y: 330, width: 44, height: 182))
                cg.fill(CGRect(x: 1070, y: 330, width: 44, height: 182))
                cg.fill(CGRect(x: 914, y: 296, width: 220, height: 44))
            } else {
                UIColor(hex: 0x3A3A44).setFill()
                cg.fill(CGRect(x: 824, y: 420, width: 400, height: 92))
                UIColor.white.withAlphaComponent(0.88).setFill()
                cg.fill(CGRect(x: 864, y: 250, width: 320, height: 150))
                draw("SCREEN", center: CGPoint(x: 1024, y: 325), size: 34, weight: .heavy, color: UIColor(hex: 0x1C1C1E))
            }

            draw(title, center: CGPoint(x: 1024, y: 130), size: 64, weight: .heavy, color: .white)
            draw(subtitle, center: CGPoint(x: 1024, y: 205), size: 30, weight: .semibold, color: accent)
            draw("FRONT", center: CGPoint(x: 1024, y: 930), size: 28, weight: .bold, color: .white)
            draw("LEFT", center: CGPoint(x: 512, y: 930), size: 28, weight: .bold, color: .white)
            draw("RIGHT", center: CGPoint(x: 1536, y: 930), size: 28, weight: .bold, color: .white)
            draw("BEHIND", center: CGPoint(x: 60, y: 930), size: 28, weight: .bold, color: .white)
            draw("BEHIND", center: CGPoint(x: 1988, y: 930), size: 28, weight: .bold, color: .white)
            draw("SAMPLE 360° · replace with a real capture", center: CGPoint(x: 1024, y: 985), size: 22, weight: .semibold, color: UIColor.white.withAlphaComponent(0.6))
        }
    }

    private static func draw(_ text: String, center: CGPoint, size: CGFloat, weight: UIFont.Weight, color: UIColor) {
        let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color]
        let string = text as NSString
        let measured = string.size(withAttributes: attributes)
        string.draw(at: CGPoint(x: center.x - measured.width / 2, y: center.y - measured.height / 2), withAttributes: attributes)
    }
}

struct SphereView: UIViewRepresentable {
    let image: UIImage
    var useMotion: Bool

    final class Coordinator: NSObject, SCNSceneRendererDelegate {
        let cameraNode = SCNNode()
        let motion = CMMotionManager()
        var material: SCNMaterial?
        var currentImage: UIImage?
        var yaw: Float = 0
        var pitch: Float = 0
        var fieldOfView: CGFloat = 75
        var useMotion = false

        func applyOrientation() {
            let yawRotation = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))
            if useMotion, let attitude = motion.deviceMotion?.attitude {
                let q = attitude.quaternion
                let device = simd_quatf(ix: Float(q.x), iy: Float(q.y), iz: Float(q.z), r: Float(q.w))
                let base = simd_quatf(angle: -.pi / 2, axis: SIMD3<Float>(1, 0, 0))
                cameraNode.simdOrientation = yawRotation * base * device
            } else {
                cameraNode.simdOrientation = yawRotation * simd_quatf(angle: pitch, axis: SIMD3<Float>(1, 0, 0))
            }
        }

        func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
            if useMotion {
                applyOrientation()
            }
        }

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard let view = gesture.view, view.bounds.height > 0 else { return }
            let translation = gesture.translation(in: view)
            gesture.setTranslation(.zero, in: view)
            let factor = Float(fieldOfView) / Float(view.bounds.height) * .pi / 180
            yaw += Float(translation.x) * factor
            if !useMotion {
                pitch = max(-1.4, min(1.4, pitch + Float(translation.y) * factor))
            }
            applyOrientation()
        }

        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            fieldOfView = max(35, min(100, fieldOfView / gesture.scale))
            gesture.scale = 1
            cameraNode.camera?.fieldOfView = fieldOfView
        }

        func setMotion(_ enabled: Bool) {
            guard enabled != useMotion else { return }
            useMotion = enabled
            if enabled, motion.isDeviceMotionAvailable {
                motion.deviceMotionUpdateInterval = 1 / 60
                motion.startDeviceMotionUpdates(using: .xArbitraryZVertical)
            } else {
                motion.stopDeviceMotionUpdates()
                applyOrientation()
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> SCNView {
        let scene = SCNScene()
        let sphere = SCNSphere(radius: 10)
        sphere.segmentCount = 96
        let material = SCNMaterial()
        material.diffuse.contents = image
        material.diffuse.contentsTransform = SCNMatrix4MakeScale(-1, 1, 1)
        material.diffuse.wrapS = .repeat
        material.cullMode = .front
        material.lightingModel = .constant
        sphere.materials = [material]
        scene.rootNode.addChildNode(SCNNode(geometry: sphere))
        context.coordinator.material = material
        context.coordinator.currentImage = image

        let camera = SCNCamera()
        camera.zNear = 0.1
        camera.fieldOfView = context.coordinator.fieldOfView
        context.coordinator.cameraNode.camera = camera
        scene.rootNode.addChildNode(context.coordinator.cameraNode)

        let view = SCNView()
        view.scene = scene
        view.pointOfView = context.coordinator.cameraNode
        view.backgroundColor = .black
        view.antialiasingMode = .multisampling4X
        view.delegate = context.coordinator
        view.isPlaying = true
        view.addGestureRecognizer(UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:))))
        view.addGestureRecognizer(UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePinch(_:))))
        context.coordinator.applyOrientation()
        context.coordinator.setMotion(useMotion)
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        if context.coordinator.currentImage !== image {
            context.coordinator.material?.diffuse.contents = image
            context.coordinator.currentImage = image
            context.coordinator.yaw = 0
            context.coordinator.pitch = 0
            context.coordinator.applyOrientation()
        }
        context.coordinator.setMotion(useMotion)
    }

    static func dismantleUIView(_ view: SCNView, coordinator: Coordinator) {
        coordinator.motion.stopDeviceMotionUpdates()
    }
}

struct VenuePhotoViewer: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    let photo: VenuePhoto

    @State private var image: UIImage?
    @State private var failed = false
    @State private var useMotion = false
    @State private var confirmDelete = false
    @State private var zoom: CGFloat = 1
    @State private var lastZoom: CGFloat = 1

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let image {
                switch photo.format {
                case .sphere:
                    SphereView(image: image, useMotion: useMotion)
                        .ignoresSafeArea()
                case .panorama:
                    GeometryReader { geo in
                        ScrollView(.horizontal) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .frame(height: geo.size.height)
                        }
                        .scrollIndicators(.hidden)
                        .defaultScrollAnchor(.center)
                    }
                    .ignoresSafeArea()
                case .flat:
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .scaleEffect(zoom)
                        .gesture(
                            MagnifyGesture()
                                .onChanged { value in
                                    zoom = max(1, min(5, lastZoom * value.magnification))
                                }
                                .onEnded { _ in
                                    lastZoom = zoom
                                }
                        )
                        .onTapGesture(count: 2) {
                            withAnimation(.spring(response: 0.3)) {
                                zoom = 1
                                lastZoom = 1
                            }
                        }
                }
            } else if failed {
                ContentUnavailableView("Couldn't Load Photo", systemImage: "wifi.exclamationmark", description: Text("Check your connection and try again."))
                    .environment(\.colorScheme, .dark)
            } else {
                ZStack {
                    if let thumb = UIImage(data: photo.thumbnail) {
                        Image(uiImage: thumb)
                            .resizable()
                            .scaledToFit()
                            .blur(radius: 8)
                            .opacity(0.6)
                    }
                    ProgressView()
                        .controlSize(.large)
                        .tint(.white)
                }
            }

            VStack {
                HStack(spacing: 10) {
                    CircleIconButton(systemName: "xmark", onDark: true) {
                        dismiss()
                    }
                    Spacer()
                    if photo.format == .sphere, image != nil {
                        Button {
                            useMotion.toggle()
                        } label: {
                            Label(useMotion ? "Motion On" : "Motion Off", systemImage: useMotion ? "gyroscope" : "hand.draw")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .background(useMotion ? VColor.accent : Color.white.opacity(0.14), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    if appState.canDelete(photo) {
                        CircleIconButton(systemName: "trash", onDark: true) {
                            confirmDelete = true
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)

                Spacer()

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        if !photo.format.badge.isEmpty {
                            Text(photo.format.badge)
                                .font(.system(size: 10.5, weight: .heavy))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(VColor.accent, in: Capsule())
                        }
                        if photo.isOrganizer {
                            Label("Official", systemImage: "checkmark.seal.fill")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(VColor.success)
                        }
                    }
                    Text(photo.anchorName)
                        .font(.system(size: 17, weight: .bold))
                    if !photo.caption.isEmpty {
                        Text(photo.caption)
                            .font(.system(size: 13.5))
                            .opacity(0.9)
                    }
                    Text("\(photo.authorName) · \(DateText.relative(photo.createdAt))\(photo.format == .sphere ? " · drag or move your phone to look around" : "")")
                        .font(.system(size: 11.5))
                        .opacity(0.65)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .environment(\.colorScheme, .dark)
                .padding(12)
            }
        }
        .task(id: photo.id) {
            image = nil
            failed = false
            let loaded = await appState.venueImage(for: photo)
            image = loaded
            failed = loaded == nil
        }
        .alert("Delete this photo?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                Task {
                    await appState.deleteVenuePhoto(photo)
                    dismiss()
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}

struct VenuePhotoGallery: View {
    @Environment(AppState.self) private var appState

    let eventID: UUID
    let pass: Pass?
    var title = "Community Photo Guide"

    @State private var filter = "all"
    @State private var showUpload = false
    @State private var viewerPhoto: VenuePhoto?

    private var filters: [(String, String)] {
        [("all", "All"), ("360", "360° Views")] + PhotoCategory.allCases.map { ($0.rawValue, $0.title) }
    }

    var body: some View {
        let all = appState.venuePhotos(for: eventID)
        let photos = all.filter { photo in
            switch filter {
            case "all":
                return true
            case "360":
                return photo.format != .flat
            default:
                return photo.category.rawValue == filter
            }
        }

        VStack(alignment: .leading, spacing: 12) {
            SectionLabel("\(title) · \(all.count)")

            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(filters, id: \.0) { key, label in
                        let active = key == filter
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                filter = key
                            }
                        } label: {
                            Text(label)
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
                Button {
                    showUpload = true
                } label: {
                    Color.clear
                        .aspectRatio(1, contentMode: .fit)
                        .overlay {
                            VStack(spacing: 5) {
                                Image(systemName: "camera.on.rectangle")
                                    .font(.system(size: 20))
                                Text("Add Photo / 360°")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .multilineTextAlignment(.center)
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
                    Button {
                        viewerPhoto = photo
                    } label: {
                        Color.clear
                            .aspectRatio(1, contentMode: .fit)
                            .overlay {
                                if let thumb = UIImage(data: photo.thumbnail) {
                                    Image(uiImage: thumb)
                                        .resizable()
                                        .scaledToFill()
                                }
                            }
                            .overlay(alignment: .bottomLeading) {
                                Text(photo.anchorName)
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 5)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom))
                            }
                            .overlay(alignment: .topTrailing) {
                                if !photo.format.badge.isEmpty {
                                    Text(photo.format.badge)
                                        .font(.system(size: 9, weight: .heavy))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 3)
                                        .background(VColor.accent, in: Capsule())
                                        .padding(5)
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(VColor.hair, lineWidth: 1))
                    }
                    .buttonStyle(PressableStyle(scale: 0.96))
                }
            }

            if photos.isEmpty {
                EmptyHint(filter == "360" ? "No 360° views yet — add one so attendees can preview the venue." : "No photos here yet — help other attendees by adding one.")
            }
        }
        .sheet(isPresented: $showUpload) {
            VenuePhotoUploadSheet(eventID: eventID, anchors: appState.photoAnchors(eventID: eventID, pass: pass))
        }
        .fullScreenCover(item: $viewerPhoto) { photo in
            VenuePhotoViewer(photo: photo)
                .id(photo.id)
                .toastHost()
        }
    }
}

struct VenuePhotoUploadSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    let eventID: UUID
    let anchors: [PhotoAnchorOption]

    @State private var anchorID: String
    @State private var caption = ""
    @State private var item: PhotosPickerItem?
    @State private var prepared: PreparedPhoto?
    @State private var isProcessing = false
    @State private var isUploading = false
    @State private var errorText: String?

    init(eventID: UUID, anchors: [PhotoAnchorOption]) {
        self.eventID = eventID
        self.anchors = anchors
        _anchorID = State(initialValue: anchors.first?.id ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Where was this taken?") {
                    Picker("Location", selection: $anchorID) {
                        ForEach(anchors) { anchor in
                            Label(anchor.name, systemImage: anchor.icon).tag(anchor.id)
                        }
                    }
                }

                Section {
                    PhotosPicker(selection: $item, matching: .images) {
                        Label(prepared == nil ? "Choose Photo" : "Choose a Different Photo", systemImage: "photo.on.rectangle")
                    }
                    if isProcessing {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Optimising for upload…")
                                .foregroundStyle(VColor.gray)
                        }
                    }
                    if let prepared, let thumb = UIImage(data: prepared.thumbnail) {
                        Image(uiImage: thumb)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        LabeledContent("Detected as", value: prepared.format.title)
                        LabeledContent("Upload size", value: "\(prepared.width)×\(prepared.height) · \(prepared.full.count / 1024) KB")
                    }
                    if let errorText {
                        Label(errorText, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .font(.system(size: 13))
                    }
                } header: {
                    Text("Photo")
                } footer: {
                    Text("360°: a 2:1 photo sphere (Google Street View app → Create → Photo sphere, or any 360° camera). Panorama: iPhone Camera → Pano. Anything else shows as a normal photo. Images are compressed to under 700 KB.")
                }

                Section("Caption (optional)") {
                    TextField("e.g. Shortest queue is on the left side", text: $caption, axis: .vertical)
                        .lineLimit(2...4)
                }
            }
            .navigationTitle("Add Venue Photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        upload()
                    } label: {
                        if isUploading {
                            ProgressView()
                        } else {
                            Text("Upload")
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(prepared == nil || isUploading || anchors.isEmpty)
                }
            }
            .onChange(of: item) { _, newItem in
                load(newItem)
            }
        }
        .toastHost()
    }

    private func load(_ newItem: PhotosPickerItem?) {
        guard let newItem else { return }
        isProcessing = true
        errorText = nil
        prepared = nil
        Task {
            let data = try? await newItem.loadTransferable(type: Data.self)
            let result = await Task.detached(priority: .userInitiated) {
                data.flatMap { PhotoPrep.prepare($0) }
            }.value
            isProcessing = false
            if let result {
                prepared = result
            } else {
                errorText = "Couldn't read that image. Try a JPEG or HEIC photo."
            }
        }
    }

    private func upload() {
        guard let prepared, let anchor = anchors.first(where: { $0.id == anchorID }) else { return }
        isUploading = true
        Task {
            let success = await appState.uploadVenuePhoto(eventID: eventID, anchor: anchor, caption: caption, prepared: prepared)
            isUploading = false
            if success {
                appState.showToast("\(prepared.format.title) added to \(anchor.name)", icon: "photo.fill")
                dismiss()
            }
        }
    }
}
