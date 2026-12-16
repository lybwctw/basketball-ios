import AVFoundation
import Combine
import Foundation

final class CameraController: ObservableObject {
    let session = AVCaptureSession()
    @Published private(set) var error: String?
    private let queue = DispatchQueue(label: "camera.session")
    private var active = false
    private var requesting = false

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
                if !session.isRunning { session.startRunning() }
            }
        default:
            error = "请在「设置」中允许此应用访问相机"
        }
    }

    func flip() {
        queue.async { [self] in
            guard let input = session.inputs.first as? AVCaptureDeviceInput else { return }
            _ = select(input.device.position == .back ? .front : .back)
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
