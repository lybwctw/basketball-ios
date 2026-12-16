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

    func setActive(_ value: Bool) {
        active = value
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

    private var grayscale = false

    func toggleGrayscale() {
        queue.async { [self] in
            grayscale.toggle()
            configureOutput()
        }
    }

    private func configureOutput() {
        guard let connection = output.connection(with: .video) else { return }
        connection.videoOrientation = .portrait
        connection.automaticallyAdjustsVideoMirroring = false
        connection.isVideoMirrored = (session.inputs.first as? AVCaptureDeviceInput)?.device.position == .front
        connection.isEnabled = grayscale
        if !grayscale { frames.clear() }
    }

    func flip() {
        queue.async { [self] in
            guard let input = session.inputs.first as? AVCaptureDeviceInput else { return }
            _ = select(input.device.position == .back ? .front : .back)
            configureOutput()
        }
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
    let queue = DispatchQueue(label: "camera.grayscale")
    let layer = CALayer()
    private let context = CIContext()

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard connection.isEnabled, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let image = CIImage(cvPixelBuffer: buffer)
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0])
        display(context.createCGImage(image, from: image.extent))
    }

    func clear() {
        // Clear after any frame that was already rendering when the user tapped.
        queue.async { self.display(nil) }
    }

    private func display(_ image: CGImage?) {
        DispatchQueue.main.async { [layer] in
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.contents = image
            CATransaction.commit()
        }
    }
}
