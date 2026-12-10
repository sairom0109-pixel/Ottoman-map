import SwiftUI
import AppKit

final class MapNavigationState: ObservableObject {
    @Published private(set) var preview: CGImage?
    @Published var viewport = MapProjection.bounds
    @Published var hasSelection = false
    private var previewRevision = 0
    private let previewQueue = DispatchQueue(label: "OttomanMap.minimap", qos: .utility)

    func makePreview(_ territories: [(CGPath, NSColor)]) {
        previewRevision += 1
        let revision = previewRevision
        let fills = territories.map { ($0.0, $0.1.cgColor) }
        previewQueue.async { [weak self] in
            let image = Self.drawPreview(fills)
            DispatchQueue.main.async { [weak self] in
                guard let self, previewRevision == revision else { return }
                preview = image
            }
        }
    }

    private static func drawPreview(_ territories: [(CGPath, CGColor)]) -> CGImage? {
        let world = MapProjection.bounds
        let width = 368
        let height = 184
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let scale = CGFloat(width) / world.width
        context.translateBy(x: -world.minX * scale, y: -world.minY * scale)
        context.scaleBy(x: scale, y: scale)
        for (path, color) in territories {
            context.setFillColor(color)
            context.addPath(path)
            context.fillPath()
        }
        return context.makeImage()
    }
}

struct MapNavigator: View {
    @ObservedObject var state: MapNavigationState
    let focus: (CGPoint) -> Void
    let zoomOut: () -> Void
    let zoomIn: () -> Void
    let focusSelection: () -> Void
    let showWorld: () -> Void

    private let world = MapProjection.bounds
    private let previewSize = CGSize(width: 184, height: 92)

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                if let image = state.preview {
                    Image(decorative: image, scale: 2)
                }
                Canvas { context, size in
                    let scale = size.width / world.width
                    let transform = CGAffineTransform(a: scale, b: 0, c: 0, d: -scale,
                                                      tx: -world.minX * scale, ty: world.maxY * scale)
                    let view = state.viewport.intersection(world)
                    guard !view.isNull else { return }
                    let frame = view.applying(transform).insetBy(dx: 0.7, dy: 0.7)
                    guard frame.width > 0, frame.height > 0 else { return }
                    context.fill(Path(frame), with: .color(Color(nsColor: MapArtwork.brass).opacity(0.10)))
                    context.stroke(Path(frame), with: .color(Color(nsColor: MapArtwork.brass)), lineWidth: 1)
                }
            }
            .frame(width: previewSize.width, height: previewSize.height)
            .background(Color(nsColor: MapArtwork.ocean))
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay {
                RoundedRectangle(cornerRadius: 4).strokeBorder(Color(nsColor: MapArtwork.brass).opacity(0.4))
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                let x = min(1, max(0, value.location.x / previewSize.width))
                let y = min(1, max(0, value.location.y / previewSize.height))
                focus(CGPoint(x: world.minX + x * world.width, y: world.maxY - y * world.height))
            })
            .accessibilityLabel("Mini harita")
            .help("Kamerayı taşımak için tıkla veya sürükle")

            MapZoomControls(zoomOut: zoomOut, zoomIn: zoomIn, focusSelection: focusSelection,
                            canFocus: state.hasSelection, showWorld: showWorld)
        }
        .frame(width: StrategyHUDLayout.navigatorWidth, height: StrategyHUDLayout.navigatorHeight)
        .strategyPanel()
    }
}
