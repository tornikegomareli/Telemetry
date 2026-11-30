import SwiftUI

/// An area graph that scrolls in from the right. Values are fractions, 0...1.
struct Sparkline: View {
    var values: [Double]
    var color: Color
    var capacity = History.capacity
    var lineWidth: CGFloat = 1.25

    var body: some View {
        Canvas { context, size in
            guard values.count > 1 else { return }
            let step = size.width / CGFloat(max(capacity - 1, 1))
            let startX = size.width - CGFloat(values.count - 1) * step
            var line = Path()
            for (index, value) in values.enumerated() {
                let point = CGPoint(x: startX + CGFloat(index) * step,
                                    y: size.height * (1 - CGFloat(min(max(value, 0), 1))))
                if index == 0 { line.move(to: point) } else { line.addLine(to: point) }
            }
            var area = line
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            area.addLine(to: CGPoint(x: startX, y: size.height))
            area.closeSubpath()
            context.fill(area, with: .color(color.opacity(0.28)))
            context.stroke(line, with: .color(color), lineWidth: lineWidth)
        }
    }
}

/// Scales raw values (bytes/s, watts) to 0...1 against the largest value, but never below `floor`.
func normalized(_ values: [Double], floor: Double) -> [Double] {
    let top = max(values.max() ?? 0, floor)
    return values.map { $0 / top }
}

/// A horizontal bar made of colored parts. Fractions should sum to 1 or less.
struct SegmentBar: View {
    struct Segment: Identifiable {
        var fraction: Double
        var color: Color
        var id: Int
    }

    var segments: [Segment]
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                ForEach(segments) { segment in
                    Rectangle()
                        .fill(segment.color)
                        .frame(width: proxy.size.width * CGFloat(min(max(segment.fraction, 0), 1)))
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: height)
        .background(.quaternary)
        .clipShape(.capsule)
    }
}

/// A single-value horizontal bar.
struct Meter: View {
    var fraction: Double
    var color: Color

    var body: some View {
        SegmentBar(segments: [.init(fraction: fraction, color: color, id: 0)], height: 5)
    }
}
