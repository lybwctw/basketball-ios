import AVFoundation
import SwiftUI

@main
struct CameraApp: App {
    @StateObject private var camera = CameraController()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            ZStack {
                #if targetEnvironment(simulator)
                CourtPreview(camera: camera).ignoresSafeArea()
                #else
                CameraPreview(camera: camera)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { camera.toggle() }
                #endif
                if let frame = camera.result {
                    Boxes(frame: frame, trails: camera.trails).ignoresSafeArea().allowsHitTesting(false)
                }
                if let error = camera.error {
                    Text(error).padding().background(.black.opacity(0.7))
                } else {
                    Controls(camera: camera)
                }
            }
            .foregroundColor(.white)
            .background(Color.black.ignoresSafeArea())
            #if !targetEnvironment(simulator)
            .onAppear { camera.setActive(phase == .active) }
            .onChange(of: phase) { camera.setActive($0 == .active) }
            #endif
        }
    }
}

private struct Controls: View {
    @ObservedObject var camera: CameraController
    @Environment(\.verticalSizeClass) private var verticalSize

    var body: some View {
        VStack(alignment: .leading) {
            Group {
                if let frame = camera.result {
                    VStack(alignment: .leading, spacing: 3) {
                        timing("预处理", frame.preprocess)
                        timing("推理", frame.inference)
                        timing("后处理", frame.postprocess)
                        if let ms = frame.tracking { timing("追踪", ms) }
                    }
                } else {
                    Text(camera.detecting ? "正在加载…" : "已暂停")
                }
            }
            .font(.caption.monospacedDigit())
            .padding(9)
            .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 10))
            .allowsHitTesting(false)
            Spacer()
            let layout = verticalSize == .compact ? AnyLayout(HStackLayout(spacing: 24))
                                                  : AnyLayout(VStackLayout(spacing: 0))
            layout {
                threshold("Conf", $camera.thresholds.conf)
                threshold("IoU", $camera.thresholds.iou)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .background(.black.opacity(0.68), in: RoundedRectangle(cornerRadius: 18))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 6) {
                Button(camera.tracking ? "追踪" : "检测") { camera.tracking.toggle() }
                    .frame(width: 64, height: 44)
                    .background(camera.tracking ? Color.mint : .black.opacity(0.7), in: Capsule())
                    .foregroundColor(camera.tracking ? .black : .white)
                if camera.tracking {
                    Button("轨迹") { camera.trails.toggle() }
                        .frame(width: 64, height: 44)
                        .background(camera.trails ? Color.mint : .black.opacity(0.7), in: Capsule())
                        .foregroundColor(camera.trails ? .black : .white)
                }
            }
            .font(.subheadline.bold())
            .padding(.trailing, 16)
            .padding(.top, 8)
        }
    }

    private func timing(_ title: String, _ ms: Double) -> some View {
        HStack {
            Text(title).frame(width: 42, alignment: .leading)
            Text(String(format: "%.2f ms", ms))
        }
    }

    private func threshold(_ title: String, _ value: Binding<Float>) -> some View {
        HStack {
            Text(title).frame(width: 38, alignment: .leading)
            Slider(value: value, in: 0...1, step: 0.01)
                .tint(.mint)
                .accessibilityLabel(title)
            Text(String(format: "%.2f", value.wrappedValue)).frame(width: 40)
        }
        .font(.subheadline.monospacedDigit())
        .frame(minHeight: 44)
    }
}

private final class PreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    weak var camera: CameraController?

    override func layoutSubviews() {
        super.layoutSubviews()
        syncOrientation()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        syncOrientation()
    }

    func syncOrientation() {
        guard let value = window?.windowScene?.interfaceOrientation else { return }
        let direction: AVCaptureVideoOrientation
        switch value {
        case .portrait: direction = .portrait
        case .landscapeLeft: direction = .landscapeLeft
        case .landscapeRight: direction = .landscapeRight
        default: return
        }
        if preview.connection?.videoOrientation != direction {
            preview.connection?.videoOrientation = direction
        }
        DispatchQueue.main.async { [weak camera] in camera?.rotate(to: value) }
    }
}

private struct CameraPreview: UIViewRepresentable {
    let camera: CameraController

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.camera = camera
        view.preview.videoGravity = .resizeAspectFill
        view.preview.session = camera.session
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {
        view.syncOrientation()
    }
}
