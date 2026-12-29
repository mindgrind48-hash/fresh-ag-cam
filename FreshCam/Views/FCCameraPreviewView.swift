import SwiftUI
import AVFoundation

public struct FCCameraPreviewView: UIViewRepresentable {
    public let camera: FCCameraEngine
    public let extraDigitalScale: CGFloat
    public let onTapFocus: (CGPoint, CGPoint) -> Void
    public let onPinchZoom: (CGFloat) -> Void

    public init(
        camera: FCCameraEngine,
        extraDigitalScale: CGFloat = 1.0,
        onTapFocus: @escaping (CGPoint, CGPoint) -> Void,
        onPinchZoom: @escaping (CGFloat) -> Void = { _ in }
    ) {
        self.camera = camera
        self.extraDigitalScale = extraDigitalScale
        self.onTapFocus = onTapFocus
        self.onPinchZoom = onPinchZoom
    }

    public func makeUIView(context: Context) -> FCPreviewContainerView {
        let view = FCPreviewContainerView()
        view.clipsToBounds = true
        view.previewLayer.session = camera.session
        view.previewLayer.videoGravity = .resizeAspectFill
        camera.attachedPreviewLayer = view.previewLayer

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        view.addGestureRecognizer(tap)

        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePinch(_:)))
        view.addGestureRecognizer(pinch)
        return view
    }

    public func updateUIView(_ uiView: FCPreviewContainerView, context: Context) {
        context.coordinator.camera = camera
        context.coordinator.onTapFocus = onTapFocus
        context.coordinator.onPinchZoom = onPinchZoom
        if uiView.previewLayer.session !== camera.session {
            uiView.previewLayer.session = camera.session
        }
        if camera.attachedPreviewLayer !== uiView.previewLayer {
            camera.attachedPreviewLayer = uiView.previewLayer
        }
        let s = max(1.0, extraDigitalScale)
        let targetTransform = s > 1.01 ? CGAffineTransform(scaleX: s, y: s) : .identity
        if uiView.previewLayer.affineTransform() != targetTransform {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            uiView.previewLayer.setAffineTransform(targetTransform)
            CATransaction.commit()
        }
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(camera: camera, onTapFocus: onTapFocus, onPinchZoom: onPinchZoom)
    }

    public final class Coordinator: NSObject {
        var camera: FCCameraEngine
        var onTapFocus: (CGPoint, CGPoint) -> Void
        var onPinchZoom: (CGFloat) -> Void
        private var pinchStartZoom: CGFloat = 1.0

        init(
            camera: FCCameraEngine,
            onTapFocus: @escaping (CGPoint, CGPoint) -> Void,
            onPinchZoom: @escaping (CGFloat) -> Void
        ) {
            self.camera = camera
            self.onTapFocus = onTapFocus
            self.onPinchZoom = onPinchZoom
        }

        @MainActor @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view as? FCPreviewContainerView else { return }
            let pt = gesture.location(in: view)
            let devPt = view.previewLayer.captureDevicePointConverted(fromLayerPoint: pt)
            onTapFocus(pt, devPt)
        }

        @MainActor @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            switch gesture.state {
            case .began:
                pinchStartZoom = camera.state.displayZoomFactor
            case .changed:
                let minZ = camera.state.minDisplayZoom
                let maxZ = camera.state.maxDisplayZoom
                let next = min(max(pinchStartZoom * gesture.scale, minZ), maxZ)
                onPinchZoom(next)
            default:
                break
            }
        }
    }
}

public final class FCPreviewContainerView: UIView {
    public override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    public var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
}
