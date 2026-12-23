#if targetEnvironment(simulator)
import SwiftUI

struct CourtPreview: View {
    @ObservedObject var camera: CameraController


    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let unit = min(w, h)
            let ball = CGRect(x: w * 0.57, y: h * 0.46, width: unit * 0.105, height: unit * 0.105)
            let player = CGRect(x: w * 0.43 - unit * 0.15, y: h * 0.52 - unit * 0.18,
                                width: unit * 0.30, height: unit * 0.36)
            ZStack {
                LinearGradient(colors: [Color(red: 0.05, green: 0.13, blue: 0.21),
                                        Color(red: 0.08, green: 0.39, blue: 0.40)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Group {
                    Rectangle().frame(width: 2)
                    Circle().stroke(lineWidth: 2).frame(width: unit * 0.74)
                    Rectangle().stroke(lineWidth: 2).padding(22)
                }.foregroundStyle(.white.opacity(0.24))
                Image(systemName: "figure.basketball").resizable().scaledToFit()
                    .frame(width: player.width, height: player.height)
                    .position(x: player.midX, y: player.midY)
                Image(systemName: "basketball.fill").resizable().foregroundStyle(.orange)
                    .frame(width: ball.width, height: ball.height)
                    .position(x: ball.midX, y: ball.midY)
                Text("模拟画面 · 示例数据").font(.caption.bold()).opacity(0.75)
                    .position(x: w / 2, y: h * 0.75)
            }
            .task(id: geo.size) {
                let trail = [CGPoint(x: ball.midX + unit * 0.22, y: ball.midY + unit * 0.14),
                             CGPoint(x: ball.midX + unit * 0.11, y: ball.midY + unit * 0.045),
                             CGPoint(x: ball.midX, y: ball.midY)]
                let boxes = [Box(rect: player, category: 0, score: 0.96, trackID: 7),
                             Box(rect: ball, category: 32, score: 0.91, trackID: 4, trail: trail)]
                camera.showSample(Detection(boxes: boxes, size: geo.size, preprocess: 1.24,
                                            inference: 8.51, postprocess: 0.92, tracking: 0.31))
            }
        }
        .task {
            guard CommandLine.arguments.contains("-capture") else { return }
            for mode in ["portrait", "landscape"] {
                let wide = mode == "landscape"
                for attempt in 0..<60 {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                        .first(where: { $0.activationState == .foregroundActive }),
                        let window = scene.windows.first(where: { $0.isKeyWindow }) else { continue }
                    if (window.bounds.width > window.bounds.height) != wide {
                        if attempt % 6 == 0 {
                            scene.requestGeometryUpdate(.iOS(interfaceOrientations: wide ? .landscapeRight : .portrait))
                        }
                        continue
                    }
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    let bounds = window.bounds
                    guard (bounds.width > bounds.height) == wide else { continue }
                    let image = UIGraphicsImageRenderer(bounds: bounds).image { _ in
                        window.drawHierarchy(in: bounds, afterScreenUpdates: true)
                    }
                    let url = URL.documentsDirectory.appendingPathComponent(mode + ".png")
                    try? image.pngData()?.write(to: url, options: .atomic)
                    break
                }
            }
        }
    }
}
#endif
