import SwiftUI

// MARK: - 封面底纹
//
// 小星首页/账户页的封面是一张「蓝色天空 + 铅笔」的实拍图，我们没法打包照片，
// 就用同一套色带的渐变 + 几道柔光笔触去还原那种质感。

struct CoverBackdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(
                stops: Theme.coverStops,
                startPoint: .leading,
                endPoint: .trailing
            )

            // 黄色铅笔
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(hex: "#F2C94C").opacity(0.60))
                .frame(width: 210, height: 30)
                .rotationEffect(.degrees(26))
                .blur(radius: 9)
                .offset(x: 92, y: -38)

            // 蓝色笔杆
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(hex: "#2F6EA8").opacity(0.55))
                .frame(width: 220, height: 26)
                .rotationEffect(.degrees(17))
                .blur(radius: 10)
                .offset(x: 116, y: 16)

            // 一点粉色笔尖
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(hex: "#E8756E").opacity(0.40))
                .frame(width: 180, height: 22)
                .rotationEffect(.degrees(31))
                .blur(radius: 12)
                .offset(x: 138, y: 60)

            // 左右两端压一点暗，保证白字可读
            LinearGradient(
                colors: [Color.black.opacity(0.14), .clear, Color.black.opacity(0.05)],
                startPoint: .leading,
                endPoint: .trailing
            )
        }
    }
}

// MARK: - 环形图

struct DonutSlice: Identifiable {
    let id: Int
    let value: Double
    let color: Color
}

struct DonutChart: View {
    let slices: [DonutSlice]
    var lineWidth: CGFloat = 13
    var centerTitle: String = ""
    var centerValue: String = ""

    private var total: Double {
        max(slices.reduce(0) { $0 + $1.value }, 0.0001)
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Theme.chip, lineWidth: lineWidth)

            ForEach(slices.indices, id: \.self) { index in
                Circle()
                    .trim(from: start(at: index), to: end(at: index))
                    .stroke(slices[index].color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                    .rotationEffect(.degrees(-90))
            }

            VStack(spacing: 0) {
                Text(centerTitle)
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.textSecondary)
                Text(centerValue)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            .padding(.horizontal, lineWidth + 2)
        }
    }

    private func start(at index: Int) -> CGFloat {
        let before = slices.prefix(index).reduce(0) { $0 + $1.value }
        return CGFloat(before / total)
    }

    private func end(at index: Int) -> CGFloat {
        let before = slices.prefix(index).reduce(0) { $0 + $1.value }
        let after = before + slices[index].value
        return CGFloat(min(after / total, 1))
    }
}

// MARK: - 平滑面积走势

struct AreaTrendChart: View {
    let values: [Double]
    let tint: Color
    var height: CGFloat = 104

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let pts = points(in: size)

            ZStack {
                if pts.count >= 2 {
                    areaPath(pts, height: size.height)
                        .fill(
                            LinearGradient(
                                colors: [tint.opacity(0.32), tint.opacity(0.02)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                    linePath(pts)
                        .stroke(tint, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                }
            }
        }
        .frame(height: height)
    }

    private func points(in size: CGSize) -> [CGPoint] {
        guard values.count >= 2 else { return [] }
        let peak = max(values.max() ?? 0, 0.0001)
        let stepX = size.width / CGFloat(values.count - 1)
        let usable = max(size.height - 10, 1)

        return values.enumerated().map { index, value in
            let ratio = CGFloat(max(value, 0) / peak)
            return CGPoint(
                x: CGFloat(index) * stepX,
                y: size.height - 5 - ratio * usable
            )
        }
    }

    /// Catmull-Rom 转三次贝塞尔，得到小星那种「山峰」曲线
    private func linePath(_ pts: [CGPoint]) -> Path {
        var path = Path()
        guard pts.count >= 2 else { return path }
        path.move(to: pts[0])

        for index in 0..<(pts.count - 1) {
            let p0 = pts[max(index - 1, 0)]
            let p1 = pts[index]
            let p2 = pts[index + 1]
            let p3 = pts[min(index + 2, pts.count - 1)]

            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
            path.addCurve(to: p2, control1: c1, control2: c2)
        }
        return path
    }

    private func areaPath(_ pts: [CGPoint], height: CGFloat) -> Path {
        var path = linePath(pts)
        guard let first = pts.first, let last = pts.last else { return path }
        path.addLine(to: CGPoint(x: last.x, y: height))
        path.addLine(to: CGPoint(x: first.x, y: height))
        path.closeSubpath()
        return path
    }
}
