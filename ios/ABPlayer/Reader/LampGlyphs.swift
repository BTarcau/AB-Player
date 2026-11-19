import SwiftUI

/// Small one-colour drawings taken from the Lamplight mark (see
/// Scripts/make-icon.swift), in the same 1024-point artwork coordinates:
/// - `.book`: the mark's open book, its fanned pages.
/// - `.listen`: the lamp turned into a speaker, its sound falling on the book
///   where the light would.
struct LampGlyph: View {
    enum Kind { case book, listen }
    let kind: Kind

    private static let spine = CGPoint(x: 512, y: 872)
    /// The left-hand pages; the right-hand ones mirror them about the spine.
    private static let pages: [(top: CGPoint, bottom: CGPoint, upper: CGPoint, lower: CGPoint)] = [
        (CGPoint(x: 194, y: 556), CGPoint(x: 208, y: 628), CGPoint(x: 410, y: 640), CGPoint(x: 392, y: 700)),
        (CGPoint(x: 140, y: 622), CGPoint(x: 160, y: 692), CGPoint(x: 370, y: 690), CGPoint(x: 360, y: 750)),
        (CGPoint(x: 104, y: 708), CGPoint(x: 136, y: 768), CGPoint(x: 330, y: 740), CGPoint(x: 336, y: 800)),
    ]

    private var bounds: CGRect {
        kind == .book
            ? CGRect(x: 104, y: 556, width: 816, height: 316)
            : CGRect(x: 104, y: 128, width: 816, height: 744)
    }

    var body: some View {
        Canvas { ctx, size in
            let b = bounds
            let scale = min(size.width / b.width, size.height / b.height)
            ctx.translateBy(x: (size.width - b.width * scale) / 2, y: (size.height - b.height * scale) / 2)
            ctx.scaleBy(x: scale, y: scale)
            ctx.translateBy(x: -b.minX, y: -b.minY)
            let ink = GraphicsContext.Shading.foreground
            ctx.fill(Self.book, with: ink)
            if kind == .listen {
                ctx.fill(Self.speaker, with: ink)
                ctx.stroke(Self.waves, with: ink, style: StrokeStyle(lineWidth: 36, lineCap: .round, lineJoin: .round))
            }
        }
        .accessibilityHidden(true)
    }

    private static var book: Path {
        var path = Path()
        for mirrored in [false, true] {
            func m(_ q: CGPoint) -> CGPoint { mirrored ? CGPoint(x: 2 * spine.x - q.x, y: q.y) : q }
            for p in pages {
                path.move(to: spine)
                path.addQuadCurve(to: m(p.top), control: m(p.upper))
                path.addLine(to: m(p.bottom))
                path.addQuadCurve(to: spine, control: m(p.lower))
                path.closeSubpath()
            }
        }
        return path
    }

    /// The lamp shade as a speaker: the magnet on top, the cone flaring down.
    private static var speaker: Path {
        var path = Path(roundedRect: CGRect(x: 462, y: 128, width: 100, height: 76), cornerRadius: 14)
        path.move(to: CGPoint(x: 470, y: 214))
        path.addLine(to: CGPoint(x: 554, y: 214))
        path.addLine(to: CGPoint(x: 668, y: 356))
        path.addQuadCurve(to: CGPoint(x: 650, y: 372), control: CGPoint(x: 672, y: 372))
        path.addLine(to: CGPoint(x: 374, y: 372))
        path.addQuadCurve(to: CGPoint(x: 356, y: 356), control: CGPoint(x: 352, y: 372))
        path.closeSubpath()
        return path
    }

    /// Sound waves spreading down from the cone towards the pages.
    private static var waves: Path {
        var path = Path()
        let centre = CGPoint(x: 512, y: 372)
        for r in [64.0, 120.0, 176.0] {
            // Drawn point by point, so the arc can't take the long way round.
            let points = stride(from: 50.0, through: 130.0, by: 5).map { deg in
                CGPoint(x: centre.x + r * cos(deg * .pi / 180), y: centre.y + r * sin(deg * .pi / 180))
            }
            path.move(to: points[0])
            points.dropFirst().forEach { path.addLine(to: $0) }
        }
        return path
    }
}
