import AVFoundation
import SwiftUI

@main
struct CameraApp: App {
    @StateObject private var camera = CameraController()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            ZStack(alignment: .bottomTrailing) {
                CameraPreview(session: camera.session, grayscaleLayer: camera.grayscaleLayer)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        camera.detect(using: camera.engine, enabled: !camera.detecting || camera.inferenceError != nil)
                    }
                if let result = camera.result {
                    Boxes(frame: result)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }
                if let message = camera.error {
                    Text(message)
                        .multilineTextAlignment(.center)
                        .padding()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(spacing: 10) {
                        HStack {
                            ForEach(Engine.allCases, id: \.self) { engine in
                                Button {
                                    camera.detect(using: engine, enabled: true)
                                } label: {
                                    Text(engine.supported ? engine.rawValue : "Core AI · iOS 27+")
                                        .font(.subheadline.bold())
                                        .padding(.horizontal, 12)
                                        .frame(height: 44)
                                        .background(camera.engine == engine ? Color.blue : Color.clear, in: Capsule())
                                }
                                .disabled(!engine.supported)
                                .opacity(engine.supported ? 1 : 0.65)
                            }
                        }
                        .background(.black.opacity(0.6), in: Capsule())
                        Text(status)
                            .font(.footnote.monospacedDigit())
                            .padding(8)
                            .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
                            .allowsHitTesting(false)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
                    Button(action: camera.toggleGrayscale) {
                        Image(systemName: "circle.lefthalf.filled")
                            .font(.title2)
                            .foregroundColor(camera.grayscale ? .yellow : .white)
                            .frame(width: 60, height: 60)
                            .background(.black.opacity(0.55), in: Circle())
                    }
                    .accessibilityLabel(camera.grayscale ? "恢复彩色" : "灰度预览")
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button(action: camera.flip) {
                        Image(systemName: "camera.rotate.fill")
                            .font(.system(size: 26))
                            .frame(width: 60, height: 60)
                            .background(.black.opacity(0.55), in: Circle())
                    }
                    .accessibilityLabel("切换前后摄像头")
                    .padding(24)
                }
            }
            .foregroundColor(.white)
            .background(Color.black.ignoresSafeArea())
            .onAppear { camera.setActive(phase == .active) }
            .onChange(of: phase) { camera.setActive($0 == .active) }
        }
    }

    private var status: String {
        if !camera.detecting { return "检测已暂停 · 轻点画面继续" }
        if let error = camera.inferenceError { return error + " · 轻点重试" }
        guard let frame = camera.result else { return "正在加载 YOLOv8n…" }
        let rate = frame.fps > 0 ? String(format: "%.1f", frame.fps) : "—"
        return "YOLOv8n   " + rate + " FPS   " + String(format: "%.1f ms", frame.milliseconds)
    }
}

final class PreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var grayscaleLayer: CALayer?

    override func layoutSubviews() {
        super.layoutSubviews()
        grayscaleLayer?.frame = bounds
    }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    let grayscaleLayer: CALayer

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        let preview = view.layer as! AVCaptureVideoPreviewLayer
        preview.videoGravity = .resizeAspectFill
        preview.session = session
        grayscaleLayer.contentsGravity = .resizeAspectFill
        view.clipsToBounds = true
        view.grayscaleLayer = grayscaleLayer
        view.layer.addSublayer(grayscaleLayer)
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {}
}
