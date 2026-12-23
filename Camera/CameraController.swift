import AVFoundation
import Combine
import ImageIO
import UIKit

final class CameraController: ObservableObject {
    let session = AVCaptureSession()
    @Published private(set) var result: Detection?
    #if targetEnvironment(simulator)
    func showSample(_ frame: Detection) { result = frame }
    #endif
    @Published private(set) var error: String?
    @Published private(set) var detecting = true
    @Published var tracking = true {
        didSet { updateProcessor() }
    }
    @Published var trails = true
    @Published var thresholds = Thresholds() {
        didSet {
            processor.queue.async { [processor, thresholds] in processor.thresholds = thresholds }
        }
    }

    private let processor = FrameProcessor()
    private let sessionQueue = DispatchQueue(label: "camera.session")
    private var orientation: UIInterfaceOrientation = .portrait
    private var active = false
    private var requesting = false
    private var generation = 0

    func setActive(_ value: Bool) {
        active = value
        guard active else {
            updateProcessor()
            sessionQueue.async { [session] in session.stopRunning() }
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
            updateProcessor()
            sessionQueue.async { [self] in
                if session.inputs.isEmpty && !configureSession() {
                    DispatchQueue.main.async { self.error = "无法打开后置摄像头" }
                    return
                }
                if !session.isRunning { session.startRunning() }
            }
        default:
            error = "请在「设置」中允许此应用访问相机"
        }
    }

    private func configureSession() -> Bool {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return false }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .hd1280x720
        session.addInput(input)
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(processor, queue: processor.queue)
        guard session.canAddOutput(output) else {
            session.removeInput(input)
            return false
        }
        session.addOutput(output)
        output.connection(with: .video)?.videoOrientation = .landscapeRight
        return true
    }

    func rotate(to value: UIInterfaceOrientation) {
        guard orientation != value, value != .unknown else { return }
        orientation = value
        updateProcessor()
    }

    func toggle() {
        detecting.toggle()
        updateProcessor()
    }

    private func updateProcessor() {
        generation += 1
        result = nil
        let token = generation
        let enabled = active && detecting
        // Rotate the sensor image before letterboxing, using the same orientation as the preview.
        let rotation: CGImagePropertyOrientation
        switch orientation {
        case .landscapeRight: rotation = .up
        case .landscapeLeft: rotation = .down
        case .portraitUpsideDown: rotation = .left
        default: rotation = .right
        }
        processor.queue.async { [processor, weak self, tracking] in
            processor.tracker = tracking ? ByteTracker() : nil
            processor.rotation = rotation
            processor.report = nil
            guard enabled else { return }
            processor.report = { [weak self] response in
                DispatchQueue.main.async {
                    guard let self, self.generation == token else { return }
                    switch response {
                    case .success(let detection): self.result = detection
                    case .failure(let error):
                        self.result = nil
                        self.error = error.localizedDescription
                    }
                }
            }
        }
    }
}

private final class FrameProcessor: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let queue = DispatchQueue(label: "camera.frames", qos: .userInitiated)
    let detector = Detector()
    var tracker: ByteTracker?
    var rotation = CGImagePropertyOrientation.right
    var thresholds = Thresholds()
    var report: ((Result<Detection, Error>) -> Void)?

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard let report, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        do {
            var filter = thresholds
            if tracker != nil { filter.conf = min(0.10, thresholds.conf) }
            var frame = try detector.detect(buffer, orientation: rotation, thresholds: filter)
            if let tracker {
                let start = ProcessInfo.processInfo.systemUptime
                frame.boxes = tracker.update(frame.boxes, threshold: thresholds.conf,
                                             time: CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds)
                frame.tracking = (ProcessInfo.processInfo.systemUptime - start) * 1000
            }
            report(.success(frame))
        } catch {
            self.report = nil
            report(.failure(error))
        }
    }
}
