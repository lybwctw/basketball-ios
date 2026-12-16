import AVFoundation
import Combine
import Foundation
import CoreImage
import QuartzCore

final class CameraController: ObservableObject {
    let session = AVCaptureSession()
    @Published private(set) var error: String?
    private let queue = DispatchQueue(label: "camera.session")
    private var active = false
    private var requesting = false
    private let frames = FrameRenderer()
    var grayscaleLayer: CALayer { frames.layer }
    private let output = AVCaptureVideoDataOutput()
    @Published private(set) var engine = Engine.ml
    @Published private(set) var detecting = true
    @Published private(set) var result: Detection?
    @Published private(set) var inferenceError: String?
    @Published private(set) var grayscale = false
    private var generation = 0
    private var lastSample = 0.0
    private var count = 0
    private var fps = 0.0

    func detect(using choice: Engine, enabled: Bool) {
        guard choice.supported else { return }
        engine = choice
        detecting = enabled
        restartDetection()
    }

    private func restartDetection() {
        generation += 1
        result = nil
        inferenceError = nil
        count = 0
        fps = 0
        lastSample = 0
        let token = generation
        let selected = active && detecting ? engine : nil
        queue.async { [self] in
            frames.queue.async { [weak self] in
                self?.frames.engine = selected
                self?.frames.generation = token
                self?.frames.report = { [weak self] response in
                    DispatchQueue.main.async {
                        guard let self, self.generation == token else { return }
                        switch response {
                        case .success(var frame):
                            self.updateRate(&frame)
                            self.result = frame
                        case .failure(let error):
                            self.result = nil
                            self.inferenceError = error.localizedDescription
                        }
                    }
                }
            }
        }
    }

    private func updateRate(_ frame: inout Detection) {
        let now = CACurrentMediaTime()
        if lastSample == 0 { lastSample = now }
        else { count += 1 }
        if now - lastSample >= 1 {
            fps = Double(count) / (now - lastSample)
            lastSample = now
            count = 0
        }
        frame.fps = fps
    }

    func setActive(_ value: Bool) {
        active = value
        restartDetection()
        guard active else {
            queue.async { [session] in session.stopRunning() }
            return
        }

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .notDetermined:
            guard !requesting else { return }
            requesting = true
            AVCaptureDevice.requestAccess(for: .video) { [weak self] _ in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.requesting = false
                    if self.active { self.setActive(true) }
                }
            }
        case .authorized:
            error = nil
            queue.async { [self] in
                if session.inputs.isEmpty && !select(.back) && !select(.front) {
                    DispatchQueue.main.async { self.error = "无法打开相机" }
                    return
                }
                if session.outputs.isEmpty {
                    session.sessionPreset = .hd1280x720
                    output.alwaysDiscardsLateVideoFrames = true
                    output.setSampleBufferDelegate(frames, queue: frames.queue)
                    if session.canAddOutput(output) { session.addOutput(output) }
                }
                configureOutput()
                if !session.isRunning { session.startRunning() }
            }
        default:
            error = "请在「设置」中允许此应用访问相机"
        }
    }

    func toggleGrayscale() {
        grayscale.toggle()
        frames.queue.async { [frames, grayscale] in
            frames.grayscale = grayscale
            if !grayscale { frames.display(nil) }
        }
    }

    private func configureOutput() {
        guard let connection = output.connection(with: .video) else { return }
        connection.videoOrientation = .portrait
        connection.automaticallyAdjustsVideoMirroring = false
        connection.isVideoMirrored = (session.inputs.first as? AVCaptureDeviceInput)?.device.position == .front
    }

    func flip() {
        queue.async { [self] in
            guard let input = session.inputs.first as? AVCaptureDeviceInput else { return }
            _ = select(input.device.position == .back ? .front : .back)
            configureOutput()
        }
        restartDetection()
    }

    // All session changes run on the same queue, including rapid taps.
    private func select(_ position: AVCaptureDevice.Position) -> Bool {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
              let input = try? AVCaptureDeviceInput(device: device) else { return false }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        let previous = session.inputs.first
        if let previous { session.removeInput(previous) }
        guard session.canAddInput(input) else {
            if let previous, session.canAddInput(previous) { session.addInput(previous) }
            return false
        }
        session.addInput(input)
        return true
    }
}

private final class FrameRenderer: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let queue = DispatchQueue(label: "camera.frames")
    let detector = Detector()
    var engine: Engine?
    var generation = 0
    var grayscale = false
    var report: ((Result<Detection, Error>) -> Void)?
    private var busy = false
    let layer = CALayer()
    private let context = CIContext()

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard connection.isEnabled, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        // Drop inference frames while busy, keeping the preview responsive during model loading.
        if let engine, let report, !busy {
            busy = true
            let token = generation
            Task.detached(priority: .userInitiated) { [self] in
                let response: Result<Detection, Error>
                do { response = .success(try await detector.detect(buffer, engine: engine)) }
                catch { response = .failure(error) }
                queue.async { [self] in
                    busy = false
                    guard generation == token else { return }
                    if case .failure = response { self.engine = nil }
                    report(response)
                }
            }
        }
        guard grayscale else { return }
        let image = CIImage(cvPixelBuffer: buffer)
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0])
        display(context.createCGImage(image, from: image.extent))
    }

    func display(_ image: CGImage?) {
        DispatchQueue.main.async { [layer] in
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.contents = image
            CATransaction.commit()
        }
    }
}
