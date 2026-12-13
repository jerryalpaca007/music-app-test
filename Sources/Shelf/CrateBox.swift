import SwiftUI
import AppKit

/// The wooden crate the records stand in, seen from just above its front: a rim, inner walls that
/// drop into the dark, and a front board with a hand-hold. Drawn once; the records scroll over it.
struct CrateBox: View {
    static let rim: CGFloat = 20        // thickness of the side and back boards
    static let wall: CGFloat = 12       // how much of each inner face shows
    static let front: CGFloat = 66

    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            let open = CGRect(x: Self.rim, y: Self.rim, width: w - 2 * Self.rim, height: h - Self.rim - Self.front)
            // rim: the back board across the top, the side boards running down from it
            Self.board(context, CGRect(x: 0, y: 0, width: w, height: h - Self.front), shade: 0, upright: true, offset: 0)
            Self.board(context, CGRect(x: 0, y: 0, width: w, height: Self.rim), shade: 0, upright: false, offset: 90)
            for x in [Self.rim, w - Self.rim] {     // the joints
                Self.line(context, CGPoint(x: x, y: 0), CGPoint(x: x, y: Self.rim), .black.opacity(0.55))
            }

            // The inner faces of the two sides. The back one is behind the records, so none is drawn:
            // a ledge there would stop short of them and read as a second, lower rim.
            context.fill(Path(open), with: .color(Color(white: 0.03)))
            for (x, shade) in [(open.minX, 0.62), (open.maxX - Self.wall, 0.52)] {
                var face = context
                face.clip(to: Path(CGRect(x: x, y: open.minY, width: Self.wall, height: open.height)))
                Self.board(face, open, shade: shade, upright: true, offset: 170)
            }

            // worn edges catching the light
            Self.line(context, CGPoint(x: 0, y: 0.5), CGPoint(x: w, y: 0.5), .white.opacity(0.28))
            Self.line(context, CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: h), .white.opacity(0.12))
            Self.line(context, CGPoint(x: open.minX - 0.5, y: open.minY), CGPoint(x: open.minX - 0.5, y: open.maxY), .white.opacity(0.18))
            Self.line(context, CGPoint(x: open.maxX + 0.5, y: open.minY), CGPoint(x: open.maxX + 0.5, y: open.maxY), .white.opacity(0.18))
            Self.line(context, CGPoint(x: open.minX, y: open.minY - 0.5), CGPoint(x: open.maxX, y: open.minY - 0.5), .black.opacity(0.6))
            for x in [Self.rim / 2, w - Self.rim / 2] { Self.nail(context, CGPoint(x: x, y: Self.rim / 2)) }
        }
    }

    /// The board nearest the eye, laid over the bottom of the records.
    struct Front: View {
        var body: some View {
            Canvas { context, size in
                let w = size.width, h = size.height, lip: CGFloat = 11
                let face = CGRect(x: 0, y: lip, width: w, height: h - lip)
                CrateBox.board(context, CGRect(x: 0, y: 0, width: w, height: lip), shade: 0, upright: false, offset: 20)
                CrateBox.board(context, face, shade: 0.16, upright: false, offset: 120)
                context.fill(Path(face), with: .linearGradient(Gradient(colors: [.clear, .black.opacity(0.35)]),
                                                               startPoint: CGPoint(x: 0, y: face.minY), endPoint: CGPoint(x: 0, y: face.maxY)))
                CrateBox.line(context, CGPoint(x: 0, y: 0.5), CGPoint(x: w, y: 0.5), .white.opacity(0.34))
                CrateBox.line(context, CGPoint(x: 0, y: lip), CGPoint(x: w, y: lip), .black.opacity(0.55))
                CrateBox.line(context, CGPoint(x: 0, y: lip + 1), CGPoint(x: w, y: lip + 1), .white.opacity(0.12))

                // box joints where the sides meet this board: end grain showing through, alternately
                for x in [0, w - CrateBox.rim] {
                    var y = lip + 1
                    var odd = true
                    while y < h - 1 {
                        let finger = CGRect(x: x, y: y, width: CrateBox.rim, height: min(11, h - y))
                        if odd {
                            CrateBox.board(context, finger, shade: 0.38, upright: true, offset: 60)
                            context.stroke(Path(finger), with: .color(.black.opacity(0.45)), lineWidth: 0.7)
                        }
                        odd.toggle(); y += 11
                    }
                }

                // the hand-hold cut through the board
                let slot = CGRect(x: w / 2 - 58, y: face.midY - 10, width: 116, height: 20)
                let hole = Path(roundedRect: slot, cornerRadius: 10)
                context.fill(hole, with: .linearGradient(Gradient(colors: [.black, Color(red: 0.09, green: 0.05, blue: 0.03)]),
                                                         startPoint: CGPoint(x: 0, y: slot.minY), endPoint: CGPoint(x: 0, y: slot.maxY)))
                context.stroke(hole, with: .linearGradient(Gradient(colors: [.black.opacity(0.8), .white.opacity(0.3)]),
                                                           startPoint: CGPoint(x: 0, y: slot.minY), endPoint: CGPoint(x: 0, y: slot.maxY)), lineWidth: 1.4)

                // stencilled ink, soaked into the grain
                if w > 380 {
                    for (text, x) in [("33⅓ RPM", slot.minX / 2 + 8), ("SHELF", w - slot.minX / 2 - 8)] {
                        context.draw(Text(text).font(.system(size: 12, weight: .black)).tracking(3).foregroundColor(.black.opacity(0.8)),
                                     at: CGPoint(x: x, y: face.midY))
                    }
                }
                for x in [CrateBox.rim + 10, w - CrateBox.rim - 10] {
                    for y in [face.minY + 11, face.maxY - 11] { CrateBox.nail(context, CGPoint(x: x, y: y)) }
                }
            }
            .frame(height: CrateBox.front)
        }
    }

    private static func line(_ context: GraphicsContext, _ a: CGPoint, _ b: CGPoint, _ color: Color) {
        context.stroke(Path { $0.move(to: a); $0.addLine(to: b) }, with: .color(color), lineWidth: 1)
    }

    private static func nail(_ context: GraphicsContext, _ at: CGPoint) {
        let head = CGRect(x: at.x - 3.5, y: at.y - 3.5, width: 7, height: 7)
        context.fill(Path(ellipseIn: head.offsetBy(dx: 0, dy: 1.2)), with: .color(.black.opacity(0.55)))
        context.fill(Path(ellipseIn: head), with: .radialGradient(Gradient(colors: [Color(white: 0.78), Color(white: 0.22)]),
                                                                  center: CGPoint(x: at.x - 1.2, y: at.y - 1.4), startRadius: 0, endRadius: 4.5))
    }

    /// A plank: grain running across it, or down it when `upright`. `offset` picks another part of the timber.
    private static func board(_ context: GraphicsContext, _ rect: CGRect, shade: Double, upright: Bool, offset: CGFloat) {
        var c = context
        c.clip(to: Path(rect))
        var area = rect
        if upright {                    // draw it lying down, turned a quarter
            c.translateBy(x: rect.maxX, y: rect.minY)
            c.rotate(by: .degrees(90))
            area = CGRect(x: 0, y: 0, width: rect.height, height: rect.width)
        }
        c.fill(Path(area), with: .tiledImage(grain, origin: CGPoint(x: area.minX - offset, y: area.minY - offset / 3), scale: 0.5))
        if shade > 0 { c.fill(Path(area), with: .color(.black.opacity(shade))) }
    }

    /// Walnut, painted once: a warm ground, wavy growth lines, a few knots and fine pores.
    private static let grain: Image = {
        let w = 1600, h = 512
        let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        var seed: UInt64 = 0x5E1F
        func random() -> CGFloat {      // the same planks every launch
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat(seed >> 40) / CGFloat(1 << 24)
        }
        func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat) -> CGColor { CGColor(red: r, green: g, blue: b, alpha: a) }
        context.setFillColor(color(0.36, 0.22, 0.13, 1))
        context.fill(CGRect(x: 0, y: 0, width: w, height: h))
        // whole numbers of waves across the width, so the tile joins up with itself
        let turn = CGFloat.pi * 2 / CGFloat(w)
        for _ in 0..<230 {
            let y = random() * CGFloat(h), dark = random() < 0.68
            let a1 = 2 + random() * 9, p1 = random() * 7, a2 = random() * 3, p2 = random() * 7
            let k1 = CGFloat(1 + Int(random() * 2)), k2 = CGFloat(4 + Int(random() * 6))
            context.setStrokeColor(dark ? color(0.11, 0.055, 0.025, 0.12 + random() * 0.4) : color(0.62, 0.42, 0.24, 0.06 + random() * 0.2))
            context.setLineWidth(0.8 + random() * (dark ? 4 : 7))
            for wrap in [-CGFloat(h), 0, CGFloat(h)] {
                context.move(to: CGPoint(x: 0, y: y + wrap + a1 * sin(p1) + a2 * sin(p2)))
                for x in stride(from: CGFloat(16), through: CGFloat(w), by: 16) {
                    context.addLine(to: CGPoint(x: x, y: y + wrap + a1 * sin(x * turn * k1 + p1) + a2 * sin(x * turn * k2 + p2)))
                }
                context.strokePath()
            }
        }
        for _ in 0..<5 {                // knots
            let at = CGPoint(x: 80 + random() * CGFloat(w - 160), y: 40 + random() * CGFloat(h - 80))
            for ring in 0..<6 {
                let rx = CGFloat(5 + ring * 6), ry = CGFloat(3 + ring * 2)
                context.setStrokeColor(color(0.09, 0.045, 0.02, 0.55 - CGFloat(ring) * 0.08))
                context.setLineWidth(2.2)
                context.strokeEllipse(in: CGRect(x: at.x - rx, y: at.y - ry, width: rx * 2, height: ry * 2))
            }
            context.setFillColor(color(0.07, 0.035, 0.015, 0.8))
            context.fillEllipse(in: CGRect(x: at.x - 5, y: at.y - 3, width: 10, height: 6))
        }
        for _ in 0..<5200 {             // pores
            context.setFillColor(color(0.08, 0.04, 0.02, 0.15 + random() * 0.35))
            context.fill(CGRect(x: random() * CGFloat(w), y: random() * CGFloat(h), width: 2 + random() * 9, height: 1))
        }
        return Image(decorative: context.makeImage()!, scale: 1)
    }()
}
