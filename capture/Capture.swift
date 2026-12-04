import AVFoundation
import CoreImage
import SwiftUI

final class Camera: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    @Published var status = "Starting camera…"

    private let queue = DispatchQueue(label: "camera")
    private var latest: CVPixelBuffer?  // touched only on `queue`
    private let context = CIContext()
    private let folder = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Transcriptase")

    func start() {
        AVCaptureDevice.requestAccess(for: .video) { allowed in
            guard allowed else {
                return self.say("Camera access denied. Allow it in System Settings > Privacy & Security > Camera.")
            }
            self.queue.async { self.configure() }
        }
    }

    private func configure() {
        let devices = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.external, .builtInWideAngleCamera], mediaType: .video, position: .unspecified
        ).devices
        guard let device = devices.first(where: { $0.deviceType == .external }) ?? devices.first,
            let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input)
        else { return say("No camera found.") }

        let output = AVCaptureVideoDataOutput()
        output.setSampleBufferDelegate(self, queue: queue)
        session.beginConfiguration()
        session.addInput(input)
        if session.canAddOutput(output) { session.addOutput(output) }
        session.commitConfiguration()

        // macOS drops a chosen format on unlock unless the session is already running.
        let pixels = { (f: AVCaptureDevice.Format) -> Int32 in
            let d = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            return d.width * d.height
        }
        let locked = (try? device.lockForConfiguration()) != nil
        if locked, let largest = device.formats.max(by: { pixels($0) < pixels($1) }) {
            device.activeFormat = largest
        }
        session.startRunning()
        if locked { device.unlockForConfiguration() }
        say("\(device.localizedName) ready. Press Space to capture.")

        if CommandLine.arguments.contains("--once") {  // self-check: save one frame, then quit
            queue.asyncAfter(deadline: .now() + 3) { exit(self.save() ? 0 : 1) }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        latest = CMSampleBufferGetImageBuffer(sampleBuffer)
    }

    func capture() { queue.async { self.save() } }

    @discardableResult
    private func save() -> Bool {
        guard let frame = latest else {
            say("No frame from the camera yet.")
            return false
        }
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyyMMdd-HHmmss-SSS"
        let file = folder.appendingPathComponent("page-\(stamp.string(from: Date())).png")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try context.writePNGRepresentation(
                of: CIImage(cvPixelBuffer: frame), to: file, format: .RGBA8,
                colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
            say("Saved \(file.path) (\(CVPixelBufferGetWidth(frame))×\(CVPixelBufferGetHeight(frame)))")
            return true
        } catch {
            say("Save failed: \(error.localizedDescription)")
            return false
        }
    }

    private func say(_ text: String) {
        print(text)
        DispatchQueue.main.async { self.status = text }
    }
}

struct Preview: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspect
        view.layer = layer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

@main
struct CaptureApp: App {
    @StateObject private var camera = Camera()

    var body: some Scene {
        WindowGroup("Transcriptase Capture") {
            VStack(spacing: 0) {
                Preview(session: camera.session)
                HStack {
                    Text(camera.status).textSelection(.enabled)
                    Spacer()
                    Button("Capture") { camera.capture() }
                        .keyboardShortcut(.space, modifiers: [])
                }
                .padding()
            }
            .frame(minWidth: 800, minHeight: 520)
            .onAppear { camera.start() }
        }
    }
}
