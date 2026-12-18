import SwiftUI
import AppKit

/// What a box of records is made of. Each page of the Albums shelf gets the next one.
enum CrateStyle: CaseIterable {
    case walnut, pine, milk, cardboard, lacquer
    static func of(_ page: Int) -> CrateStyle { allCases[page % allCases.count] }

    var name: String {
        switch self {
        case .walnut: return "Walnut crate"
        case .pine: return "Pine crate"
        case .milk: return "Milk crate"
        case .cardboard: return "Cardboard box"
        case .lacquer: return "Red lacquer box"
        }
    }
    /// Its colour, for the little squares that pick a box.
    var color: Color {
        switch self {
        case .walnut: return Color(red: 0.36, green: 0.22, blue: 0.13)
        case .pine: return Color(red: 0.72, green: 0.55, blue: 0.34)
        case .milk: return Color(red: 0.13, green: 0.27, blue: 0.55)
        case .cardboard: return Color(red: 0.6, green: 0.46, blue: 0.3)
        case .lacquer: return Color(red: 0.55, green: 0.09, blue: 0.08)
        }
    }
    /// How strongly the grain shows through the colour. Nil for walnut, which is the grain itself.
    var grain: Double? {
        switch self {
        case .walnut: return nil
        case .pine: return 0.3
        case .lacquer: return 0.16
        case .cardboard, .milk: return 0
        }
    }
    var wooden: Bool { self == .walnut || self == .pine || self == .lacquer }
}

/// The box's silhouette, leaning front and all.
struct CrateOutline: Shape {
    func path(in r: CGRect) -> Path {
        let top = r.maxY - CrateBox.front + 11
        return Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: top)); p.addLine(to: CGPoint(x: r.maxX - CrateBox.slant, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX + CrateBox.slant, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: top))
            p.closeSubpath()
        }
    }
}

/// The box the records stand in, seen from just above its front: a rim, the inside of the back and
/// sides dropping into the dark, and a front board that hides the foot of the last record.
struct CrateBox: View {
    let style: CrateStyle
    static let rim: CGFloat = 18        // thickness of the side and back boards
    static let wall: CGFloat = 14       // how much of each inner side shows
    static let back: CGFloat = 46       // how much of the inside of the back shows
    static let front: CGFloat = 92
    static let slant: CGFloat = 36      // how far each end of the front leans in by its foot

    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            let open = CGRect(x: Self.rim, y: Self.rim, width: w - 2 * Self.rim, height: h - Self.rim - Self.front)
            Self.board(context, style, CGRect(x: 0, y: 0, width: w, height: h - Self.front), shade: 0, upright: true, offset: 0)
            Self.board(context, style, CGRect(x: 0, y: 0, width: w, height: Self.rim), shade: 0, upright: false, offset: 90)
            context.fill(Path(open), with: .color(Color(white: 0.035)))

            // inside of the back board, then the two sides narrowing towards it
            let inner = CGRect(x: open.minX, y: open.minY, width: open.width, height: Self.back)
            Self.board(context, style, inner, shade: 0.55, upright: false, offset: 200)
            context.fill(Path(inner), with: .linearGradient(Gradient(colors: [.black.opacity(0.1), .black.opacity(0.7)]),
                                                            startPoint: CGPoint(x: 0, y: inner.minY), endPoint: CGPoint(x: 0, y: inner.maxY)))
            for left in [true, false] {
                let edge = left ? open.minX : open.maxX, deep = left ? edge + Self.wall : edge - Self.wall
                var face = context
                face.clip(to: Path { p in
                    p.move(to: CGPoint(x: edge, y: open.minY)); p.addLine(to: CGPoint(x: deep, y: inner.maxY))
                    p.addLine(to: CGPoint(x: deep, y: open.maxY)); p.addLine(to: CGPoint(x: edge, y: open.maxY)); p.closeSubpath()
                })
                Self.board(face, style, open, shade: left ? 0.5 : 0.38, upright: true, offset: 170)
                Self.line(context, CGPoint(x: edge, y: open.minY), CGPoint(x: deep, y: inner.maxY), .black.opacity(0.7))
            }
            if style == .milk {         // slots through the plastic
                for x in stride(from: inner.minX + 24, to: inner.maxX - 40, by: 46) {
                    context.fill(Path(roundedRect: CGRect(x: x, y: inner.minY + 10, width: 30, height: 14), cornerRadius: 4), with: .color(.black.opacity(0.85)))
                }
            }

            // edges catching the light
            Self.line(context, CGPoint(x: 0, y: 0.5), CGPoint(x: w, y: 0.5), .white.opacity(0.3))
            Self.line(context, CGPoint(x: open.minX - 0.5, y: open.minY), CGPoint(x: open.minX - 0.5, y: open.maxY), .white.opacity(0.2))
            Self.line(context, CGPoint(x: open.maxX + 0.5, y: open.minY), CGPoint(x: open.maxX + 0.5, y: open.maxY), .white.opacity(0.2))
            Self.line(context, CGPoint(x: open.minX, y: open.minY - 0.5), CGPoint(x: open.maxX, y: open.minY - 0.5), .black.opacity(0.6))
            if style.wooden { for x in [Self.rim / 2, w - Self.rim / 2] { Self.nail(context, CGPoint(x: x, y: Self.rim / 2)) } }
        }
    }

    /// The side nearest the eye, laid over the foot of the records, with a card saying what is inside.
    /// It leans back under the box, so its ends close in towards the bottom.
    struct Front: View {
        let style: CrateStyle
        let label: String
        let box: String
        var body: some View {
            Canvas { context, size in
                let w = size.width, h = size.height, lip: CGFloat = 11
                let face = CGRect(x: 0, y: lip, width: w, height: h - lip)
                CrateBox.board(context, style, CGRect(x: 0, y: 0, width: w, height: lip), shade: 0, upright: false, offset: 20)
                let slant = CrateBox.slant
                let shape = Path { p in
                    p.move(to: CGPoint(x: 0, y: lip)); p.addLine(to: CGPoint(x: w, y: lip))
                    p.addLine(to: CGPoint(x: w - slant, y: h)); p.addLine(to: CGPoint(x: slant, y: h)); p.closeSubpath()
                }
                /// How far in the end of the board is at this height.
                func lean(_ y: CGFloat) -> CGFloat { slant * (y - lip) / (h - lip) }
                let whole = context
                var context = context
                context.clip(to: Path { p in p.addRect(CGRect(x: 0, y: 0, width: w, height: lip)); p.addPath(shape) })
                CrateBox.board(context, style, face, shade: 0.14, upright: false, offset: 120)
                context.fill(Path(face), with: .linearGradient(Gradient(colors: [.clear, .black.opacity(0.35)]),
                                                               startPoint: CGPoint(x: 0, y: face.minY), endPoint: CGPoint(x: 0, y: face.maxY)))
                CrateBox.line(context, CGPoint(x: 0, y: 0.5), CGPoint(x: w, y: 0.5), .white.opacity(0.36))
                CrateBox.line(context, CGPoint(x: 0, y: lip), CGPoint(x: w, y: lip), .black.opacity(0.55))

                // the card's ends lean with the board's
                let cardWide = min(410, w - 2 * (slant + CrateBox.rim + 16))
                let card = CGRect(x: (w - cardWide) / 2, y: face.midY - 24, width: cardWide, height: 48)
                switch style {
                case .walnut, .pine, .lacquer:      // box joints at the corners
                    for left in [true, false] {
                        var y = lip + 1
                        var odd = true
                        while y < h - 1 {
                            let x = left ? lean(y + 5) : w - CrateBox.rim - lean(y + 5)
                            let finger = CGRect(x: x, y: y, width: CrateBox.rim, height: min(11, h - y))
                            if odd {
                                CrateBox.board(context, style, finger, shade: 0.34, upright: true, offset: 60)
                                context.stroke(Path(finger), with: .color(.black.opacity(0.45)), lineWidth: 0.7)
                            }
                            odd.toggle(); y += 11
                        }
                    }
                    for y in [face.minY + 14, face.maxY - 14] {
                        let inset = CrateBox.rim + 12 + lean(y)
                        for x in [inset, w - inset] { CrateBox.nail(context, CGPoint(x: x, y: y)) }
                    }
                case .milk:                         // the lattice, drawn on the leaning board so its columns close in with it
                    /// Where a point of the flat board lands: its width is squeezed to what is left at that height.
                    func onBoard(_ u: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: lean(y) + u * (w - 2 * lean(y)) / w, y: y) }
                    let cols = max(2, Int((w - 24) / 26)), across = (w - 24 - 18) / CGFloat(cols - 1)
                    for c in 0..<cols {
                        let u = 12 + CGFloat(c) * across
                        for y in stride(from: face.minY + 10, to: face.maxY - 20, by: 22) {
                            let hole = Path { p in
                                p.move(to: onBoard(u, y)); p.addLine(to: onBoard(u + 18, y))
                                p.addLine(to: onBoard(u + 18, y + 15)); p.addLine(to: onBoard(u, y + 15)); p.closeSubpath()
                            }
                            if hole.boundingRect.intersects(card.insetBy(dx: -10, dy: -4)) { continue }
                            context.stroke(hole.offsetBy(dx: 0, dy: 1.6), with: .color(.white.opacity(0.14)), style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                            context.fill(hole, with: .color(.black.opacity(0.85)))
                            context.stroke(hole, with: .color(.black.opacity(0.85)), style: StrokeStyle(lineWidth: 3, lineJoin: .round))
                        }
                    }
                case .cardboard:                    // the corrugation showing in the cut edge, and a staple at each corner
                    context.fill(Path(CGRect(x: 0, y: 2, width: w, height: lip - 4)), with: .color(.black.opacity(0.28)))
                    context.stroke(Path { p in
                        p.move(to: CGPoint(x: 0, y: lip / 2))
                        for x in stride(from: CGFloat(0), through: w, by: 1.5) {
                            p.addLine(to: CGPoint(x: x, y: lip / 2 + 2.6 * sin(x * 0.75)))
                        }
                    }, with: .color(Color(red: 0.8, green: 0.64, blue: 0.43)), lineWidth: 1.3)
                    for y in [face.minY + 16, face.maxY - 16] {
                        for x in [lean(y) + 16, w - lean(y) - 28] {
                            let staple = CGRect(x: x, y: y - 1.5, width: 12, height: 3)
                            context.fill(Path(roundedRect: staple.offsetBy(dx: 0, dy: 1.3), cornerRadius: 1.5), with: .color(.black.opacity(0.45)))
                            context.fill(Path(roundedRect: staple, cornerRadius: 1.5), with: .color(Color(white: 0.62)))
                        }
                    }
                }

                // the slanting ends and the foot, picked out so the lean reads
                whole.stroke(Path { p in
                    p.move(to: CGPoint(x: 0, y: lip)); p.addLine(to: CGPoint(x: slant, y: h - 0.5))
                    p.addLine(to: CGPoint(x: w - slant, y: h - 0.5)); p.addLine(to: CGPoint(x: w, y: lip))
                }, with: .color(.white.opacity(0.22)), lineWidth: 1)

                func slip(_ r: CGRect) -> Path {
                    let tuck = slant * r.height / (h - lip)
                    return Path { p in
                        p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
                        p.addLine(to: CGPoint(x: r.maxX - tuck, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX + tuck, y: r.maxY)); p.closeSubpath()
                    }
                }
                context.fill(slip(card.offsetBy(dx: 0, dy: 2)), with: .color(.black.opacity(0.5)))
                context.fill(slip(card), with: .color(Color(red: 0.95, green: 0.93, blue: 0.86)))
                context.stroke(slip(card.insetBy(dx: 5, dy: 3)), with: .color(.black.opacity(0.35)), lineWidth: 1)
                let ink = Color(white: 0.06)
                // long names are set smaller rather than cut off
                let room = card.width - 2 * slant * card.height / (h - lip) - 8
                /// A line set letter by letter, each leaning as the card does at that point: upright in the middle,
                /// tipped like the nearer end towards either side. Shrunk if it is wider than `room`.
                func letter(_ string: String, size: CGFloat, weight: Font.Weight, design: Font.Design, tracking: CGFloat, ink: Color, y: CGFloat) {
                    func set(_ size: CGFloat) -> [(GraphicsContext.ResolvedText, CGFloat)] {
                        string.map { ch in
                            let t = context.resolve(Text(String(ch)).font(.system(size: size, weight: weight, design: design)).foregroundColor(ink))
                            return (t, t.measure(in: CGSize(width: 100, height: 100)).width)
                        }
                    }
                    var glyphs = set(size)
                    var wide = glyphs.reduce(0) { $0 + $1.1 + tracking }
                    if wide > room {
                        let fit = room / wide
                        glyphs = set(size * fit)
                        wide = glyphs.reduce(0) { $0 + $1.1 + tracking * fit }
                    }
                    let gap = (wide - glyphs.reduce(0) { $0 + $1.1 }) / CGFloat(max(1, glyphs.count))
                    var x = card.midX - wide / 2
                    for (glyph, width) in glyphs {
                        let at = x + (width + gap) / 2
                        let skew = -(at - card.midX) / (card.width / 2) * slant / (h - lip)
                        var c = context
                        c.concatenate(CGAffineTransform(a: 1, b: 0, c: skew, d: 1, tx: at, ty: y))
                        c.draw(glyph, at: .zero)
                        x += width + gap
                    }
                }
                letter(label, size: 15, weight: .black, design: .default, tracking: 0.8, ink: ink, y: card.midY - 7)
                letter(box, size: 10, weight: .semibold, design: .monospaced, tracking: 0, ink: ink.opacity(0.75), y: card.midY + 11)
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
    private static func board(_ context: GraphicsContext, _ style: CrateStyle, _ rect: CGRect, shade: Double, upright: Bool, offset: CGFloat) {
        var c = context
        c.clip(to: Path(rect))
        if style == .cardboard {
            c.fill(Path(rect), with: .tiledImage(kraft, origin: CGPoint(x: rect.minX - offset, y: rect.minY - offset / 3), scale: 0.5))
            if shade > 0 { c.fill(Path(rect), with: .color(.black.opacity(shade))) }
            return
        }
        if let strength = style.grain {             // a painted or plain surface in the box's colour
            c.fill(Path(rect), with: .color(style.color))
            if strength == 0 {
                if shade > 0 { c.fill(Path(rect), with: .color(.black.opacity(shade))) }
                return
            }
            c.opacity = strength
        }
        var area = rect
        if upright {                    // draw it lying down, turned a quarter
            c.translateBy(x: rect.maxX, y: rect.minY)
            c.rotate(by: .degrees(90))
            area = CGRect(x: 0, y: 0, width: rect.height, height: rect.width)
        }
        c.fill(Path(area), with: .tiledImage(grain, origin: CGPoint(x: area.minX - offset, y: area.minY - offset / 3), scale: 0.5))
        c.opacity = 1
        if shade > 0 { c.fill(Path(area), with: .color(.black.opacity(shade))) }
    }

    /// Brown kraft paper, painted once: soft mottling, short fibres lying every way and a few dark flecks.
    private static let kraft: Image = {
        let w = 640, h = 640
        let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        var seed: UInt64 = 0xCAFE
        func random() -> CGFloat {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat(seed >> 40) / CGFloat(1 << 24)
        }
        func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat) -> CGColor { CGColor(red: r, green: g, blue: b, alpha: a) }
        context.setFillColor(color(0.62, 0.47, 0.31, 1))
        context.fill(CGRect(x: 0, y: 0, width: w, height: h))
        for x in stride(from: 0, to: w, by: 16) {   // the flutes, only just felt through the paper
            context.setFillColor(color(0.3, 0.2, 0.1, 0.045))
            context.fill(CGRect(x: x, y: 0, width: 7, height: h))
        }
        for _ in 0..<260 {
            let r = 10 + random() * 34
            context.setFillColor(random() < 0.5 ? color(0.4, 0.28, 0.16, 0.035) : color(0.8, 0.66, 0.46, 0.04))
            context.fillEllipse(in: CGRect(x: random() * CGFloat(w) - r, y: random() * CGFloat(h) - r, width: 2 * r, height: 2 * r))
        }
        context.setLineWidth(1)
        for _ in 0..<9000 {
            let at = CGPoint(x: random() * CGFloat(w), y: random() * CGFloat(h)), turn = random() * .pi * 2, long = 2 + random() * 7
            context.setStrokeColor(random() < 0.55 ? color(0.3, 0.19, 0.09, 0.12 + random() * 0.2) : color(0.86, 0.73, 0.52, 0.12 + random() * 0.2))
            context.move(to: at)
            context.addLine(to: CGPoint(x: at.x + long * cos(turn), y: at.y + long * sin(turn)))
            context.strokePath()
        }
        for _ in 0..<500 {
            context.setFillColor(color(0.2, 0.12, 0.05, 0.2 + random() * 0.4))
            context.fillEllipse(in: CGRect(x: random() * CGFloat(w), y: random() * CGFloat(h), width: 1 + random() * 2, height: 1 + random() * 1.5))
        }
        return Image(decorative: context.makeImage()!, scale: 1)
    }()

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
