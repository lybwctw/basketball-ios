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
                    .onTapGesture { camera.toggleGrayscale() }
                if let message = camera.error {
                    Text(message)
                        .multilineTextAlignment(.center)
                        .padding()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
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
