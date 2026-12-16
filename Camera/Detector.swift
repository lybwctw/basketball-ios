import CoreImage
import CoreML
import Foundation
import QuartzCore

enum Engine: String, CaseIterable {
    case ml = "Core ML"
    case ai = "Core AI"

    var supported: Bool {
        if self == .ml { return true }
        if #available(iOS 27, *) { return true }
        return false
    }
}

enum DetectionError: String, LocalizedError {
    case input = "无法创建 640×640 输入"
    case model = "无法载入 YOLOv8n 模型"
    case output = "模型输出格式不匹配"
    case system = "Core AI 需要 iOS 27"
    var errorDescription: String? { rawValue }
}

struct Box {
    let rect: CGRect
    let category: Int
    let score: Float

    func suppresses(_ other: Box) -> Bool {
        guard category == other.category else { return false }
        let overlap = rect.intersection(other.rect)
        guard !overlap.isEmpty else { return false }
        let area = overlap.width * overlap.height
        return area > 0.45 * (rect.width * rect.height + other.rect.width * other.rect.height - area)
    }
}

struct Detection {
    var boxes: [Box]
    var size: CGSize
    var milliseconds: Double
    var fps: Double = 0
}

typealias Prediction = (CVPixelBuffer) async throws -> [Float]

final class Detector {
    private let context = CIContext()
    private var input: CVPixelBuffer?
    private var cached: [Engine: Prediction] = [:]
    private let models = Bundle.main.bundleURL.appendingPathComponent("Models")

    private func load(_ engine: Engine) async throws -> Prediction {
        if let predict = cached[engine] { return predict }
        let predict: Prediction
        switch engine {
        case .ml:
            let package = models.appendingPathComponent("yolov8n.mlpackage")
            let compiled = try await MLModel.compileModel(at: package)
            defer { try? FileManager.default.removeItem(at: compiled) }
            let model = try MLModel(contentsOf: compiled)
            predict = { image in
                let features = try MLDictionaryFeatureProvider(dictionary: ["image": MLFeatureValue(pixelBuffer: image)])
                let result = try model.prediction(from: features)
                guard let array = result.featureValue(for: "var_911")?.multiArrayValue,
                      array.shape.map({ $0.intValue }) == [1, 84, 8400],
                      array.dataType == .float32 else { throw DetectionError.output }
                let row = array.strides[1].intValue
                let col = array.strides[2].intValue
                return array.withUnsafeBytes { bytes in
                    let values = bytes.bindMemory(to: Float.self)
                    if row == 8400 && col == 1 { return Array(values.prefix(84 * 8400)) }
                    return (0..<(84 * 8400)).map { values[($0 / 8400) * row + ($0 % 8400) * col] }
                }
            }
        case .ai:
            guard #available(iOS 27, *) else { throw DetectionError.system }
            predict = try await coreAIPredictor(url: models.appendingPathComponent("yolov8n.aimodel"))
        }
        cached[engine] = predict
        return predict
    }

    func detect(_ frame: CVPixelBuffer, engine: Engine) async throws -> Detection {
        let predict = try await load(engine)
        if input == nil {
            let attributes = [kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]]
            CVPixelBufferCreate(nil, 640, 640, kCVPixelFormatType_32BGRA, attributes as CFDictionary, &input)
        }
        guard let input else { throw DetectionError.input }
        let start = CACurrentMediaTime()
        let image = CIImage(cvPixelBuffer: frame)
        let size = image.extent.size
        let scale = 640 / max(size.width, size.height)
        let dx = (640 - size.width * scale) / 2
        let dy = (640 - size.height * scale) / 2
        let transform = CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: dx, ty: dy)
        let background = CIImage(color: CIColor(red: 0.447, green: 0.447, blue: 0.447))
        let padded = image.transformed(by: transform).composited(over: background)
        context.render(padded, to: input, bounds: CGRect(x: 0, y: 0, width: 640, height: 640),
                       colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        let output = try await predict(input)
        let boxes = try decode(output, transform: transform.inverted(), size: size)
        return Detection(boxes: boxes, size: size, milliseconds: (CACurrentMediaTime() - start) * 1000)
    }

    private func decode(_ data: [Float], transform: CGAffineTransform, size: CGSize) throws -> [Box] {
        let n = 8400
        guard data.count == 84 * n else { throw DetectionError.output }
        var candidates = [Box]()
        for i in 0..<n {
            var score: Float = 0.30
            var category = -1
            for c in 0..<80 {
                let confidence = data[(4 + c) * n + i]
                if confidence > score {
                    score = confidence
                    category = c
                }
            }
            guard category >= 0, score <= 1 else { continue }
            let width = CGFloat(data[2 * n + i])
            let height = CGFloat(data[3 * n + i])
            let rect = CGRect(x: CGFloat(data[i]) - width / 2, y: CGFloat(data[n + i]) - height / 2,
                              width: width, height: height)
                .applying(transform).intersection(CGRect(origin: .zero, size: size))
            if !rect.isEmpty { candidates.append(Box(rect: rect, category: category, score: score)) }
        }
        var boxes = [Box]()
        for candidate in candidates.sorted(by: { $0.score > $1.score }) {
            if !boxes.contains(where: { $0.suppresses(candidate) }) { boxes.append(candidate) }
            if boxes.count == 50 { break }
        }
        return boxes
    }
}
