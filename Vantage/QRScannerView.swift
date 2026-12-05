import SwiftUI
import AVFoundation
import PhotosUI
import CoreImage
import UIKit

struct QRScannerView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    let onResolved: (Pass) -> Void

    @State private var cameraStatus: CameraStatus = .checking
    @State private var torchOn = false
    @State private var useFrontCamera = false
    @State private var isProcessing = false
    @State private var detectText = "Detecting ticket…"
    @State private var showSuccess = false
    @State private var scanLineDown = false
    @State private var photoItem: PhotosPickerItem?
    @State private var successTrigger = 0

    enum CameraStatus {
        case checking
        case ready
        case denied
        case unavailable
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if cameraStatus == .ready {
                CameraPreview(isActive: !isProcessing, torchOn: torchOn, useFrontCamera: useFrontCamera) { code in
                    handle(code: code, simulated: false)
                }
                .ignoresSafeArea()

                LinearGradient(
                    colors: [.black.opacity(0.7), .black.opacity(0.1), .black.opacity(0.1), .black.opacity(0.8)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }

            VStack(spacing: 0) {
                topBar

                VStack(spacing: 4) {
                    Text("Scan")
                        .font(.system(size: 20, weight: .bold))
                    Text("Scan a Vantage pass QR code")
                        .font(.system(size: 13.5))
                        .foregroundStyle(Color(hex: 0xA1A1A6))
                }
                .foregroundStyle(.white)
                .padding(.top, 6)

                Spacer(minLength: 12)

                scanFrame

                Spacer(minLength: 12)

                Text("Hold the pass QR code inside the frame")
                    .font(.system(size: 13.5))
                    .foregroundStyle(Color(hex: 0xA1A1A6))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)

                HStack(spacing: 8) {
                    ForEach(["QR Codes", "Digital Passes", "Printed Tickets"], id: \.self) { badge in
                        Text(badge)
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color(hex: 0xC7C7CC))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(.white.opacity(0.09), in: Capsule())
                    }
                }
                .padding(.top, 10)

                Button {
                    handle(code: nil, simulated: true)
                } label: {
                    Label("Simulate Scan (Demo Pass)", systemImage: "wand.and.stars")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 11)
                        .background(VColor.brand, in: Capsule())
                        .shadow(color: VColor.accent.opacity(0.4), radius: 10, y: 6)
                }
                .buttonStyle(PressableStyle(scale: 0.95))
                .padding(.top, 18)

                controls
                    .padding(.top, 20)
                    .padding(.bottom, 26)
            }

            if isProcessing {
                detectOverlay
                    .transition(.opacity)
            }
        }
        .environment(\.colorScheme, .dark)
        .animation(.easeInOut(duration: 0.3), value: isProcessing)
        .sensoryFeedback(.success, trigger: successTrigger)
        .task {
            await checkCamera()
        }
        .onChange(of: photoItem) { _, item in
            importPhoto(item)
        }
    }

    private var topBar: some View {
        HStack {
            roundButton(systemName: "xmark", size: 36) {
                dismiss()
            }
            Spacer()
            roundButton(systemName: torchOn ? "bolt.fill" : "bolt.slash.fill", size: 36) {
                guard cameraStatus == .ready, !useFrontCamera else {
                    appState.showToast("Flashlight unavailable", icon: "bolt.slash.fill")
                    return
                }
                torchOn.toggle()
            }
            .opacity(cameraStatus == .ready ? 1 : 0.5)
        }
        .padding(.horizontal, 18)
        .padding(.top, 8)
    }

    private var scanFrame: some View {
        ZStack {
            if cameraStatus != .ready {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(.white.opacity(0.06))
                VStack(spacing: 10) {
                    Image(systemName: cameraStatus == .denied ? "video.slash.fill" : "camera.fill")
                        .font(.system(size: 26))
                    Text(cameraMessage)
                        .font(.system(size: 12.5, weight: .semibold))
                        .multilineTextAlignment(.center)
                    if cameraStatus == .denied {
                        Button("Open Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(VColor.accent)
                    }
                }
                .foregroundStyle(.white.opacity(0.75))
                .padding(24)
            }

            ScanCorners()
                .stroke(.white, style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))

            Capsule()
                .fill(LinearGradient(colors: [.clear, VColor.accent, VColor.accent2, .clear], startPoint: .leading, endPoint: .trailing))
                .frame(height: 2.5)
                .padding(.horizontal, 16)
                .shadow(color: VColor.accent.opacity(0.8), radius: 7)
                .offset(y: scanLineDown ? 116 : -116)
        }
        .frame(width: 260, height: 260)
        .contentShape(Rectangle())
        .onTapGesture {
            if cameraStatus != .ready {
                handle(code: nil, simulated: true)
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.05).repeatForever(autoreverses: true)) {
                scanLineDown = true
            }
        }
    }

    private var cameraMessage: String {
        switch cameraStatus {
        case .checking:
            return "Starting camera…"
        case .ready:
            return ""
        case .denied:
            return "Camera access is off.\nEnable it or use Simulate Scan."
        case .unavailable:
            return "No camera available here.\nTap the frame or use Simulate Scan."
        }
    }

    private var controls: some View {
        HStack(spacing: 34) {
            roundButton(systemName: "arrow.triangle.2.circlepath.camera", size: 56) {
                guard cameraStatus == .ready else {
                    appState.showToast("Camera unavailable", icon: "camera.fill")
                    return
                }
                torchOn = false
                useFrontCamera.toggle()
                appState.showToast(useFrontCamera ? "Front camera" : "Back camera", icon: "camera.rotate.fill")
            }

            Button {
                handle(code: nil, simulated: true)
            } label: {
                Image(systemName: "qrcode.viewfinder")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.black)
                    .frame(width: 72, height: 72)
                    .background(.white, in: Circle())
            }
            .buttonStyle(PressableStyle(scale: 0.9))

            PhotosPicker(selection: $photoItem, matching: .images) {
                Image(systemName: "photo.on.rectangle")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
                    .background(.white.opacity(0.14), in: Circle())
            }
            .buttonStyle(PressableStyle(scale: 0.9))
        }
    }

    private var detectOverlay: some View {
        ZStack {
            Color.black.opacity(0.55)
                .background(.ultraThinMaterial)
                .ignoresSafeArea()
            VStack(spacing: 18) {
                if showSuccess {
                    Image(systemName: "checkmark")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 64, height: 64)
                        .background(VColor.success, in: Circle())
                        .transition(.scale.combined(with: .opacity))
                } else {
                    ProgressView()
                        .controlSize(.large)
                        .tint(.white)
                }
                Text(detectText)
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .contentTransition(.opacity)
            }
        }
    }

    private func roundButton(systemName: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size > 40 ? 20 : 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(.white.opacity(0.14), in: Circle())
        }
        .buttonStyle(PressableStyle(scale: 0.9))
    }

    private func checkCamera() async {
        guard AVCaptureDevice.default(for: .video) != nil else {
            cameraStatus = .unavailable
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            cameraStatus = .ready
        case .notDetermined:
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            cameraStatus = granted ? .ready : .denied
        default:
            cameraStatus = .denied
        }
    }

    private func handle(code: String?, simulated: Bool) {
        guard !isProcessing else { return }
        isProcessing = true
        showSuccess = false
        detectText = "Detecting ticket…"
        Task {
            try? await Task.sleep(for: .milliseconds(650))
            withAnimation { detectText = "Reading QR data…" }
            try? await Task.sleep(for: .milliseconds(650))
            withAnimation { detectText = "Matching your pass…" }
            try? await Task.sleep(for: .milliseconds(450))

            let outcome: ScanOutcome
            if simulated {
                outcome = await appState.simulateScan()
            } else {
                outcome = await appState.resolveScan(code ?? "")
            }

            let pass: Pass
            switch outcome {
            case .added(let found), .alreadyYours(let found):
                pass = found
            case .claimedByOther:
                isProcessing = false
                appState.showToast("This pass is already claimed by another attendee", icon: "person.crop.circle.badge.xmark")
                return
            case .reservedForOther:
                isProcessing = false
                appState.showToast("This ticket is reserved for another email. Sign in with Google using the email it was booked under.", icon: "envelope.badge.shield.half.filled")
                return
            case .notFound:
                isProcessing = false
                appState.showToast("No Vantage pass matches this code", icon: "xmark.octagon.fill")
                return
            case .failed(let message):
                isProcessing = false
                appState.showToast(message, icon: "wifi.exclamationmark")
                return
            }

            withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) {
                showSuccess = true
                detectText = "Pass ready"
            }
            successTrigger += 1
            torchOn = false
            try? await Task.sleep(for: .milliseconds(650))
            appState.showToast("Ticket found — pass added to wallet", icon: "ticket.fill")
            onResolved(pass)
        }
    }

    private func importPhoto(_ item: PhotosPickerItem?) {
        guard let item else { return }
        Task {
            let data = try? await item.loadTransferable(type: Data.self)
            photoItem = nil
            if let data, let code = QRImageDecoder.decode(data) {
                handle(code: code, simulated: false)
            } else {
                appState.showToast("No QR code found in that photo", icon: "exclamationmark.triangle.fill")
            }
        }
    }
}

enum QRImageDecoder {
    static func decode(_ data: Data) -> String? {
        guard let image = CIImage(data: data, options: [.applyOrientationProperty: true]) else { return nil }
        let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        let features = detector?.features(in: image) ?? []
        return features.compactMap { ($0 as? CIQRCodeFeature)?.messageString }.first
    }
}

struct ScanCorners: Shape {
    var length: CGFloat = 34
    var radius: CGFloat = 16

    func path(in rect: CGRect) -> Path {
        var path = Path()

        path.move(to: CGPoint(x: rect.minX, y: rect.minY + length))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radius))
        path.addQuadCurve(to: CGPoint(x: rect.minX + radius, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + length, y: rect.minY))

        path.move(to: CGPoint(x: rect.maxX - length, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + radius), control: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + length))

        path.move(to: CGPoint(x: rect.maxX, y: rect.maxY - length))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radius))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - radius, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX - length, y: rect.maxY))

        path.move(to: CGPoint(x: rect.minX + length, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + radius, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - radius), control: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - length))

        return path
    }
}

struct CameraPreview: UIViewControllerRepresentable {
    var isActive: Bool
    var torchOn: Bool
    var useFrontCamera: Bool
    var onCode: (String) -> Void

    func makeUIViewController(context: Context) -> ScannerViewController {
        let controller = ScannerViewController()
        controller.onCode = onCode
        return controller
    }

    func updateUIViewController(_ controller: ScannerViewController, context: Context) {
        controller.onCode = onCode
        controller.isScanningEnabled = isActive
        controller.setCamera(front: useFrontCamera)
        controller.setTorch(torchOn)
    }
}

final class CaptureSessionBox: @unchecked Sendable {
    nonisolated(unsafe) let session = AVCaptureSession()
    nonisolated private let queue = DispatchQueue(label: "app.vantage.capture-session")

    nonisolated func start() {
        queue.async {
            if !self.session.isRunning {
                self.session.startRunning()
            }
        }
    }

    nonisolated func stop() {
        queue.async {
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }
}

final class ScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onCode: ((String) -> Void)?
    var isScanningEnabled = true

    private let box = CaptureSessionBox()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var currentInput: AVCaptureDeviceInput?
    private var isFrontCamera = false
    private var lastCode = ""
    private var lastCodeDate = Date.distantPast

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        configureSession()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        box.start()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        setTorch(false)
        box.stop()
    }

    private func configureSession() {
        let session = box.session
        session.beginConfiguration()
        session.sessionPreset = .high

        if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
           let input = try? AVCaptureDeviceInput(device: device),
           session.canAddInput(input) {
            session.addInput(input)
            currentInput = input
        }

        let output = AVCaptureMetadataOutput()
        if session.canAddOutput(output) {
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            if output.availableMetadataObjectTypes.contains(.qr) {
                output.metadataObjectTypes = [.qr]
            }
        }

        session.commitConfiguration()

        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        previewLayer = layer
    }

    func setTorch(_ on: Bool) {
        guard let device = currentInput?.device, device.hasTorch, device.isTorchAvailable else { return }
        let target: AVCaptureDevice.TorchMode = on ? .on : .off
        guard device.torchMode != target else { return }
        if (try? device.lockForConfiguration()) != nil {
            device.torchMode = target
            device.unlockForConfiguration()
        }
    }

    func setCamera(front: Bool) {
        guard front != isFrontCamera else { return }
        let position: AVCaptureDevice.Position = front ? .front : .back
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
              let newInput = try? AVCaptureDeviceInput(device: device) else { return }
        let session = box.session
        session.beginConfiguration()
        if let currentInput {
            session.removeInput(currentInput)
        }
        if session.canAddInput(newInput) {
            session.addInput(newInput)
            currentInput = newInput
            isFrontCamera = front
        } else if let currentInput, session.canAddInput(currentInput) {
            session.addInput(currentInput)
        }
        session.commitConfiguration()
    }

    nonisolated func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
        guard let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let value = object.stringValue else { return }
        MainActor.assumeIsolated {
            self.deliver(value)
        }
    }

    private func deliver(_ value: String) {
        guard isScanningEnabled else { return }
        let now = Date()
        if value == lastCode, now.timeIntervalSince(lastCodeDate) < 2.5 {
            return
        }
        lastCode = value
        lastCodeDate = now
        onCode?(value)
    }
}
