import CoreML
import Vision

struct Detection {
  let rect: CGRect
  let name: String
  let score: Float

  func overlaps(_ other: Detection) -> Bool {
    guard name == other.name else { return false }
    let intersection = rect.intersection(other.rect)
    guard !intersection.isNull else { return false }
    let area = intersection.width * intersection.height
    let union = rect.width * rect.height + other.rect.width * other.rect.height - area
    return area > 0.45 * union
  }
}

enum CameraFailure: Error { case model, output, camera }

final class Detector {
  private let request: VNCoreMLRequest
  private let labels: [String]

  init() throws {
    guard let bundle = Bundle.main.url(forResource: "YoloModels", withExtension: "bundle")
    else { throw CameraFailure.model }
    let url = try MLModel.compileModel(at: bundle.appendingPathComponent("yolov8n.mlpackage"))
    defer { try? FileManager.default.removeItem(at: url) }
    let model = try MLModel(contentsOf: url)
    let metadata = model.modelDescription.metadata[.creatorDefinedKey] as? [String: String]
    let names = metadata?["names"]?.components(separatedBy: "'") ?? []
    guard names.count == 161 else { throw CameraFailure.model }
    labels = (0..<80).map { names[2 * $0 + 1] }
    request = VNCoreMLRequest(model: try VNCoreMLModel(for: model))
    request.imageCropAndScaleOption = .scaleFit
  }

  func detect(_ buffer: CVPixelBuffer) throws -> [Detection] {
    try VNImageRequestHandler(cvPixelBuffer: buffer, orientation: .up, options: [:]).perform([request])
    guard let result = request.results?.first as? VNCoreMLFeatureValueObservation,
          let array = result.featureValue.multiArrayValue,
          array.shape.map({ $0.intValue }) == [1, 84, 8400],
          array.dataType == .float32 else { throw CameraFailure.output }

    let width = CGFloat(CVPixelBufferGetWidth(buffer))
    let height = CGFloat(CVPixelBufferGetHeight(buffer))
    let scale = 640 / max(width, height)
    let padX = (640 - width * scale) / 2
    let padY = (640 - height * scale) / 2
    var candidates = [Detection]()
    array.withUnsafeBytes { bytes in
      let values = bytes.bindMemory(to: Float.self)
      let channel = array.strides[1].intValue
      let step = array.strides[2].intValue
      for i in 0..<8400 {
        let offset = i * step
        var score: Float = 0.30
        var index = -1
        for c in 0..<80 {
          let value = values[offset + (4 + c) * channel]
          if value > score {
            score = value
            index = c
          }
        }
        guard index >= 0 else { continue }
        let x = CGFloat(values[offset])
        let y = CGFloat(values[offset + channel])
        let w = CGFloat(values[offset + 2 * channel])
        let h = CGFloat(values[offset + 3 * channel])
        // Undo Vision's centered square padding before preview aspect-fill.
        let rect = CGRect(x: (x - w / 2 - padX) / scale, y: (y - h / 2 - padY) / scale,
                          width: w / scale, height: h / scale)
        candidates.append(Detection(rect: rect, name: labels[index], score: score))
      }
    }
    var selected = [Detection]()
    for item in candidates.sorted(by: { $0.score > $1.score }) {
      if !selected.contains(where: { item.overlaps($0) }) { selected.append(item) }
      if selected.count == 50 { break }
    }
    return selected
  }
}
