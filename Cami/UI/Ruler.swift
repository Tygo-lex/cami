import SwiftUI

/// Liniaal die je onder een vaste wijzer door schuift.
struct Ruler: View {
    let label: String
    let valueText: String
    let position: Double
    let isActive: Bool
    let onChange: (Double) -> Void

    @State private var dragStart: Double?
    private let steps = 60
    private let spacing: CGFloat = 11

    var body: some View {
        Canvas { context, size in
            let middle = size.width / 2
            for step in 0...steps {
                let x = middle + (CGFloat(step) - CGFloat(position) * CGFloat(steps)) * spacing
                guard x > -2, x < size.width + 2 else { continue }
                let height: CGFloat = step % 10 == 0 ? 24 : (step % 5 == 0 ? 17 : 10)
                let fade = 1 - abs(x - middle) / middle * 0.8
                context.fill(Path(CGRect(x: x - 0.75, y: size.height - height, width: 1.5, height: height)),
                             with: .color(.chalk.opacity(fade)))
            }
            context.fill(Path(roundedRect: CGRect(x: middle - 1.5, y: 0, width: 3, height: size.height), cornerRadius: 1.5),
                         with: .color(isActive ? .tangerine : .chalk))
        }
        .frame(height: 44)
        .contentShape(.rect)
        .gesture(
            DragGesture(minimumDistance: 2)
                .onChanged { drag in
                    let start = dragStart ?? position
                    dragStart = start
                    onChange(min(max(start - drag.translation.width / (CGFloat(steps) * spacing), 0), 1))
                }
                .onEnded { _ in dragStart = nil }
        )
        .sensoryFeedback(.selection, trigger: dragStart == nil ? -1 : Int((position * Double(steps)).rounded()))
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(valueText)
        .accessibilityAdjustableAction { direction in
            let step = direction == .increment ? 0.05 : -0.05
            onChange(min(max(position + step, 0), 1))
        }
    }
}
