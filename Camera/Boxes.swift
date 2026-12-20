import SwiftUI

struct Boxes: View {
    let frame: Detection
    let trails: Bool

    var body: some View {
        Canvas { context, size in
            let scale = max(size.width / frame.size.width, size.height / frame.size.height)
            let dx = (size.width - frame.size.width * scale) / 2
            let dy = (size.height - frame.size.height * scale) / 2
            let viewport = CGRect(origin: .zero, size: size)
            for box in frame.boxes {
                let rect = box.rect.applying(CGAffineTransform(scaleX: scale, y: scale))
                    .offsetBy(dx: dx, dy: dy).intersection(viewport)
                guard !rect.isEmpty else { continue }
                let color: Color = box.trackID.map {
                    Color(hue: (Double($0) * 0.618034).truncatingRemainder(dividingBy: 1),
                          saturation: 0.68, brightness: 1)
                } ?? (box.category == 32 ? .orange : .mint)
                if trails && box.trail.count > 1 {
                    var path = Path()
                    path.addLines(box.trail.map { CGPoint(x: $0.x * scale + dx, y: $0.y * scale + dy) })
                    context.stroke(path, with: .color(color), lineWidth: 3)
                }
                context.stroke(Path(rect), with: .color(color), lineWidth: 2)
                let prefix = box.trackID.map { "#\($0) " } ?? ""
                let caption = prefix + labels[box.category] + " " + String(Int(box.score * 100)) + "%"
                let text = context.resolve(Text(caption).font(.caption.bold()).foregroundColor(.black))
                let measured = text.measure(in: size)
                let width = measured.width + 10
                let height = measured.height + 6
                let tag = CGRect(x: max(0, min(rect.minX, size.width - width)),
                                 y: max(0, rect.minY - height), width: width, height: height)
                context.fill(Path(tag), with: .color(color))
                context.draw(text, at: CGPoint(x: tag.midX, y: tag.midY))
            }
        }
    }
}
