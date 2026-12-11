import SwiftUI

struct ComparisonHoverTarget {
    let center: CGPoint
    let info: MeasurementHoverInfo

    static func nearest(to pointer: CGPoint, in targets: [Self], radius: CGFloat) -> MeasurementHoverInfo? {
        var nearest: MeasurementHoverInfo?
        var bestDistance = radius * radius
        for target in targets {
            let dx = pointer.x - target.center.x
            let dy = pointer.y - target.center.y
            let distance = dx * dx + dy * dy
            // Later marks are painted over earlier ones at the same position.
            if distance <= bestDistance {
                nearest = target.info
                bestDistance = distance
            }
        }
        return nearest
    }
}

struct ComparisonHoverOverlay: View {
    let size: CGSize
    let hitTest: (CGPoint) -> MeasurementHoverInfo?
    @State private var pointer: CGPoint?

    var body: some View {
        Rectangle()
            .fill(.clear)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let location): pointer = location
                case .ended: pointer = nil
                }
            }
            .overlay(alignment: .topLeading) {
                if let pointer, let info = hitTest(pointer) {
                    Text(verbatim: info.text)
                        .font(.caption.monospacedDigit())
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(.regularMaterial, in: .rect(cornerRadius: 7))
                        .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
                        .visualEffect { content, geometry in
                            let popupSize = geometry.size
                            let x = min(max(0, pointer.x - popupSize.width / 2), max(0, size.width - popupSize.width))
                            let y = pointer.y >= popupSize.height + 8 ? pointer.y - popupSize.height - 8 : pointer.y + 8
                            return content.offset(x: x, y: y)
                        }
                        .allowsHitTesting(false)
                }
            }
    }
}
