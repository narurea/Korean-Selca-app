import SwiftUI

/// 目盛りを左右に動かして値を決めるスライダー。
struct RulerSlider: View {
    let title: LocalizedStringKey
    @Binding var value: Int
    let range: ClosedRange<Int>

    @State private var dragStart: Int?

    private let pointsPerUnit: CGFloat = 4

    var body: some View {
        Canvas { context, size in
            draw(in: context, size: size)
        }
        .frame(height: 40)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 2)
                .onChanged { drag in
                    let start = dragStart ?? value
                    dragStart = start
                    let moved = Int((drag.translation.width / pointsPerUnit).rounded())
                    value = min(max(start - moved, range.lowerBound), range.upperBound)
                }
                .onEnded { _ in dragStart = nil }
        )
        .sensoryFeedback(.selection, trigger: value / 10)
        .accessibilityElement()
        .accessibilityLabel(title)
        .accessibilityValue(Text(value, format: .number))
        .accessibilityAdjustableAction { direction in
            let step = direction == .increment ? 5 : -5
            value = min(max(value + step, range.lowerBound), range.upperBound)
        }
        .accessibilityIdentifier("ruler")
    }

    private func draw(in context: GraphicsContext, size: CGSize) {
        let center = size.width / 2
        let baseline = size.height - 6
        for tick in stride(from: range.lowerBound, through: range.upperBound, by: 2) {
            let x = center + CGFloat(tick - value) * pointsPerUnit
            guard x >= 0, x <= size.width else { continue }
            let isMajor = tick % 10 == 0
            let height: CGFloat = isMajor ? 13 : 8
            // 端に向かって薄くし、続きがあるように見せる。
            let fade = 1 - abs(x - center) / center * 0.75
            context.fill(
                Path(CGRect(x: x - 0.5, y: baseline - height, width: 1, height: height)),
                with: .color(Theme.ink.opacity((isMajor ? 0.75 : 0.35) * fade))
            )
            if tick == 0 {
                context.fill(
                    Path(ellipseIn: CGRect(x: x - 2, y: baseline - 22, width: 4, height: 4)),
                    with: .color(Theme.ink.opacity(fade))
                )
            }
        }
        context.fill(
            Path(roundedRect: CGRect(x: center - 1, y: baseline - 26, width: 2, height: 26), cornerRadius: 1),
            with: .color(Theme.accent)
        )
    }
}
