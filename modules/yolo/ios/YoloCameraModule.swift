import AVFoundation
import ExpoModulesCore
import UIKit

public final class YoloCameraModule: Module {
  public func definition() -> ModuleDefinition {
    Name("YoloCamera")
    View(YoloPreview.self) {
      Events("onMountError")
      Prop("facing") { (view: YoloPreview, facing: String) in
        view.position = facing == "front" ? .front : .back
      }
      OnViewDidUpdateProps { (view: YoloPreview) in view.startIfVisible() }
    }
  }
}

private final class Capture: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
  // Serialize camera ownership across flips. Drop frames while inference is busy.
  static let queue = DispatchQueue(label: "basketball.camera")
  static let inference = DispatchQueue(label: "basketball.detection")
  static var detector: Detector?
  let session = AVCaptureSession()
  var render: (([Detection], CGSize) -> Void)?
  var failed: ((Error) -> Void)?
  private var stoppedOnError = false

  func start(_ position: AVCaptureDevice.Position) {
    do {
      if session.inputs.isEmpty {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position)
        else { throw CameraFailure.camera }
        let input = try AVCaptureDeviceInput(device: device)
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.setSampleBufferDelegate(self, queue: Self.inference)
        session.sessionPreset = .hd1280x720
        guard session.canAddInput(input) else { throw CameraFailure.camera }
        session.addInput(input)
        guard session.canAddOutput(output) else { throw CameraFailure.camera }
        session.addOutput(output)
        guard let connection = output.connection(with: .video) else { throw CameraFailure.camera }
        connection.videoOrientation = .portrait
        connection.automaticallyAdjustsVideoMirroring = false
        connection.isVideoMirrored = position == .front
      }
      session.startRunning()
      if !session.isRunning { throw CameraFailure.camera }
    } catch { failed?(error) }
  }

  func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                     from connection: AVCaptureConnection) {
    guard !stoppedOnError, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
    do {
      if Self.detector == nil { Self.detector = try Detector() }
      guard let detector = Self.detector else { throw CameraFailure.model }
      let boxes = try detector.detect(buffer)
      render?(boxes, CGSize(width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer)))
    } catch {
      stoppedOnError = true
      failed?(error)
    }
  }
}

final class YoloPreview: ExpoView {
  let onMountError = EventDispatcher()
  var position: AVCaptureDevice.Position?
  private let camera = Capture()
  private let preview = AVCaptureVideoPreviewLayer()
  private let overlay = CALayer()
  private let status = UILabel()
  private var started = false

  required init(appContext: AppContext? = nil) {
    super.init(appContext: appContext)
    clipsToBounds = true
    preview.session = camera.session
    preview.videoGravity = .resizeAspectFill
    layer.addSublayer(preview)
    layer.addSublayer(overlay)
    status.text = "  YOLOv8n 加载中  "
    status.textColor = .white
    status.backgroundColor = UIColor.black.withAlphaComponent(0.6)
    addSubview(status)
    camera.render = { [weak self] boxes, size in
      DispatchQueue.main.async { self?.drawBoxes(boxes, size) }
    }
    camera.failed = { [weak self] error in
      DispatchQueue.main.async {
        self?.onMountError(["message": String(describing: error)])
      }
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    preview.frame = bounds
    overlay.frame = bounds
    status.frame = CGRect(x: 16, y: 64, width: 200, height: 32)
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    if window == nil {
      started = false
      Capture.queue.async { [camera] in camera.session.stopRunning() }
    } else { startIfVisible() }
  }

  func startIfVisible() {
    guard window != nil, !started, let position else { return }
    started = true
    Capture.queue.async { [camera] in camera.start(position) }
  }

  private func drawBoxes(_ boxes: [Detection], _ size: CGSize) {
    let scale = max(bounds.width / size.width, bounds.height / size.height)
    let dx = (bounds.width - size.width * scale) / 2
    let dy = (bounds.height - size.height * scale) / 2
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    overlay.sublayers = nil
    var count = 0
    for box in boxes {
      let rect = box.rect.applying(CGAffineTransform(scaleX: scale, y: scale))
        .offsetBy(dx: dx, dy: dy).intersection(bounds)
      guard !rect.isEmpty else { continue }
      count += 1
      let color = box.name == "sports ball" ? UIColor.systemOrange : .systemMint
      let border = CALayer()
      border.frame = rect
      border.borderWidth = 2
      border.borderColor = color.cgColor
      overlay.addSublayer(border)
      let label = CATextLayer()
      label.string = " " + box.name + " " + String(Int(box.score * 100)) + "%"
      label.fontSize = 14
      label.contentsScale = traitCollection.displayScale
      label.backgroundColor = color.cgColor
      label.foregroundColor = UIColor.black.cgColor
      let width = label.preferredFrameSize().width + 8
      label.frame = CGRect(x: max(0, min(rect.minX, bounds.width - width)),
                           y: max(0, rect.minY - 20), width: width, height: 20)
      overlay.addSublayer(label)
    }
    status.text = "  YOLOv8n · " + String(count) + " 个目标"
    CATransaction.commit()
  }
}
