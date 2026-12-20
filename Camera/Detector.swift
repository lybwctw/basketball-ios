import CoreImage
import CoreML
import Foundation
import ImageIO
import QuartzCore

struct Thresholds {
    var conf: Float = 0.30
    var iou: Float = 0.45
}

enum DetectionError: String, LocalizedError {
    case input = "无法创建 640×640 输入"
    case output = "模型输出格式不匹配"
    var errorDescription: String? { rawValue }
}

struct Box {
    let rect: CGRect
    let category: Int
    let score: Float
    var trackID: Int?
    var trail: [CGPoint] = []

    func suppresses(_ other: Box, iou: Float) -> Bool {
        guard category == other.category else { return false }
        let overlap = rect.intersection(other.rect)
        guard !overlap.isEmpty else { return false }
        let area = overlap.width * overlap.height
        return area > CGFloat(iou) * (rect.width * rect.height + other.rect.width * other.rect.height - area)
    }
}

struct Detection {
    var boxes: [Box]
    var size: CGSize
    let preprocess: Double
    let inference: Double
    let postprocess: Double
    var tracking: Double?
}

final class Detector {
    private let context = CIContext()
    private var input: CVPixelBuffer?
    private var model: MLModel?

    func detect(_ frame: CVPixelBuffer, orientation: CGImagePropertyOrientation,
                thresholds: Thresholds) throws -> Detection {
        if model == nil {
            let package = Bundle.main.bundleURL.appendingPathComponent("Models/yolov8n.mlpackage")
            let compiled = try MLModel.compileModel(at: package)
            defer { try? FileManager.default.removeItem(at: compiled) }
            model = try MLModel(contentsOf: compiled)
        }
        if input == nil {
            let attributes = [kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]]
            CVPixelBufferCreate(nil, 640, 640, kCVPixelFormatType_32BGRA, attributes as CFDictionary, &input)
        }
        guard let input, let model else { throw DetectionError.input }
        let start = CACurrentMediaTime()
        let image = CIImage(cvPixelBuffer: frame).oriented(orientation)
        let size = image.extent.size
        let scale = 640 / max(size.width, size.height)
        let dx = (640 - size.width * scale) / 2
        let dy = (640 - size.height * scale) / 2
        let transform = CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: dx, ty: dy)
        let background = CIImage(color: CIColor(red: 0.447, green: 0.447, blue: 0.447))
        let padded = image.transformed(by: transform).composited(over: background)
        context.render(padded, to: input, bounds: CGRect(x: 0, y: 0, width: 640, height: 640),
                       colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        let features = try MLDictionaryFeatureProvider(dictionary: ["image": MLFeatureValue(pixelBuffer: input)])
        let prepared = CACurrentMediaTime()
        let prediction = try model.prediction(from: features)
        let predicted = CACurrentMediaTime()
        guard let array = prediction.featureValue(for: "var_911")?.multiArrayValue,
              array.shape.map({ $0.intValue }) == [1, 84, 8400],
              array.dataType == .float32 else { throw DetectionError.output }
        let boxes = array.withUnsafeBytes { bytes in
            decode(bytes.bindMemory(to: Float.self), row: array.strides[1].intValue,
                   col: array.strides[2].intValue, transform: transform.inverted(),
                   size: size, thresholds: thresholds)
        }
        return Detection(boxes: boxes, size: size, preprocess: (prepared - start) * 1000,
                         inference: (predicted - prepared) * 1000,
                         postprocess: (CACurrentMediaTime() - predicted) * 1000)
    }

    private func decode(_ data: UnsafeBufferPointer<Float>, row: Int, col: Int,
                        transform: CGAffineTransform, size: CGSize, thresholds: Thresholds) -> [Box] {
        var candidates = [Box]()
        for i in stride(from: 0, to: 8400 * col, by: col) {
            var score = thresholds.conf
            var category = -1
            for c in 0..<80 {
                let confidence = data[(4 + c) * row + i]
                if confidence > score {
                    score = confidence
                    category = c
                }
            }
            guard category >= 0, score <= 1 else { continue }
            let width = CGFloat(data[2 * row + i])
            let height = CGFloat(data[3 * row + i])
            let rect = CGRect(x: CGFloat(data[i]) - width / 2, y: CGFloat(data[row + i]) - height / 2,
                              width: width, height: height)
                .applying(transform).intersection(CGRect(origin: .zero, size: size))
            if !rect.isEmpty { candidates.append(Box(rect: rect, category: category, score: score)) }
        }
        var boxes = [Box]()
        for candidate in candidates.sorted(by: { $0.score > $1.score }) {
            if !boxes.contains(where: { $0.suppresses(candidate, iou: thresholds.iou) }) { boxes.append(candidate) }
            if boxes.count == 50 { break }
        }
        return boxes
    }
}
