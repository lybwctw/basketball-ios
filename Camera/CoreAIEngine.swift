import CoreAI
import CoreVideo
import Foundation

@available(iOS 27, *)
func coreAIPredictor(url: URL) async throws -> Prediction {
    let model = try await AIModel(contentsOf: url)
    guard let function = try model.loadFunction(named: "main"),
          case .ndArray(let descriptor)? = function.descriptor.inputDescriptor(of: "images"),
          descriptor.shape == [1, 3, 640, 640] else { throw DetectionError.model }

    return { image in
        var tensor = NDArray(shape: descriptor.shape, scalarType: descriptor.scalarType)
        switch descriptor.scalarType {
        case .float16: try fill(&tensor, from: image, as: Float16.self)
        case .float32: try fill(&tensor, from: image, as: Float.self)
        default: throw DetectionError.input
        }
        var outputs = try await function.run(inputs: ["images": tensor])
        guard let output = outputs.remove("output0")?.ndArray,
              output.shape == [1, 84, 8400] else { throw DetectionError.output }
        switch output.scalarType {
        case .float16:
            guard let values = output.view(as: Float16.self).contiguousElements else { throw DetectionError.output }
            return values.withUnsafeBufferPointer { $0.map { Float($0) } }
        case .float32:
            guard let values = output.view(as: Float.self).contiguousElements else { throw DetectionError.output }
            return values.withUnsafeBufferPointer { Array($0) }
        default: throw DetectionError.output
        }
    }
}

@available(iOS 27, *)
private func fill<T: BinaryFloatingPoint & BitwiseCopyable>(
    _ tensor: inout NDArray, from buffer: CVPixelBuffer, as type: T.Type
) throws {
    guard CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { throw DetectionError.input }
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(buffer) else { throw DetectionError.input }
    let stride = CVPixelBufferGetBytesPerRow(buffer)
    let plane = 640 * 640
    // The exported network expects planar RGB in [0, 1]. The camera buffer is packed BGRA.
    tensor.mutableView(as: type).withUnsafeMutablePointer { destination, _, _ in
        for y in 0..<640 {
            let row = base.advanced(by: y * stride).assumingMemoryBound(to: UInt8.self)
            for x in 0..<640 {
                let i = y * 640 + x
                destination[i] = T(Float(row[4 * x + 2]) / 255)
                destination[plane + i] = T(Float(row[4 * x + 1]) / 255)
                destination[2 * plane + i] = T(Float(row[4 * x]) / 255)
            }
        }
    }
}
