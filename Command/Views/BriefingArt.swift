import SwiftUI

/// A scalable landscape drawn in a 360 × 128 coordinate space.
struct BriefingArt: View {
    @Environment(\.colorScheme) private var scheme
    let date: Date
    var body: some View {
        let night = scheme == .dark
        let hour = Calendar.current.component(.hour, from: date)
        let dusk = hour >= 17 && hour < 21
        let late = hour >= 21 || hour < 5
        Canvas { context, size in
            context.scaleBy(x: size.width / 360, y: size.height / 128)
            func color(_ day: UInt32, _ dark: UInt32) -> Color {
                let rgb = night ? dark : day
                return Color(red: Double(rgb >> 16) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)
            }
            let rect = CGRect(x: 0, y: 0, width: 360, height: 128)
            context.fill(Path(rect), with: .linearGradient(Gradient(colors: [
                color(0xEDF5FF, 0x192640), color(0xD5EBFF, 0x203961), color(dusk ? 0xFFBD99 : late ? 0x9DB5ED : 0xACD7FF, dusk ? 0x935674 : 0x315582)
            ]), startPoint: CGPoint(x: 135, y: 110), endPoint: CGPoint(x: 350, y: 0)))
            let sun = CGPoint(x: 294, y: 37)
            let aspect = (size.width / 360) / (size.height / 128)
            for r: CGFloat in [38, 29, 20] {
                let path = Path(ellipseIn: CGRect(x: sun.x - r, y: sun.y - r * aspect, width: r * 2, height: r * 2 * aspect))
                context.fill(path, with: .color(r == 20 ? color(late ? 0xF7FAFF : 0xFFB995, 0xFFF5CF) : .white.opacity(0.19)))
            }
            func ridge(_ points: [(CGFloat, CGFloat)], _ tint: Color) {
                var path = Path()
                path.move(to: CGPoint(x: points[0].0, y: points[0].1))
                for point in points.dropFirst() { path.addLine(to: CGPoint(x: point.0, y: point.1)) }
                path.closeSubpath()
                context.fill(path, with: .color(tint))
            }
            ridge([(168,128),(228,77),(237,74),(252,61),(261,65),(286,49),(302,60),(312,56),
                   (340,68),(360,44),(360,128)], color(0xB3D4F6, 0x416497))
            ridge([(265,63),(286,49),(302,60),(290,57),(287,59),(283,55)], .white.opacity(0.62))
            ridge([(132,128),(197,95),(214,88),(243,72),(256,76),(272,87),(310,65),(325,60),
                   (343,44),(360,40),(360,128)], color(0x87B6EC, 0x355787))
            ridge([(236,96),(266,74),(275,76),(291,62),(300,64),(318,43),(327,48),(343,34),(360,51),(360,128),(236,128)], color(0x6DA7DC, 0x315078))
            ridge([(300,64),(318,43),(328,50),(343,34),(360,51),(346,44),(341,49),(340,42),(328,56),(320,49),(315,57),(315,51)], .white.opacity(0.86))
            ridge([(171,128),(203,107),(232,95),(252,90),(264,84),(282,81),(297,75),(319,79),
                   (336,67),(360,57),(360,128)], color(0x6199DB, 0x284773))
            ridge([(0,119),(54,115),(100,118),(154,112),(198,109),(235,99),(262,101),
                   (279,97),(303,90),(323,91),(360,74),(360,128),(0,128)], color(0x4082CB, 0x20365A))
            let front = color(0x245DA6, 0x11223E)
            ridge([(156,128),(207,120),(239,120),(272,113),(301,108),(327,97),(360,92),(360,128)], front)
            for i in 0..<27 {
                let x = CGFloat(257 + i * 4)
                let y = 118 - (x - 257) * 0.26 + CGFloat(i % 4)
                let h = CGFloat(5 + (i * 13 % 9)) + (x > 320 ? CGFloat(i % 5) * 4 : 0)
                for k in 0..<3 {
                    let base = y - CGFloat(k) * h * 0.23
                    let half = h * (0.21 - CGFloat(k) * 0.032)
                    ridge([(x - half,base),(x,base - h * 0.54),(x + half,base)], front)
                }
            }
            for (x, y, w): (CGFloat, CGFloat, CGFloat) in [(230,17,5),(246,11,4),(257,20,3)] {
                var bird = Path()
                bird.move(to: CGPoint(x: x-w, y: y-2))
                bird.addQuadCurve(to: CGPoint(x: x, y: y+1), control: CGPoint(x: x-2, y: y-2))
                bird.addQuadCurve(to: CGPoint(x: x+w, y: y-2), control: CGPoint(x: x+1, y: y-2))
                context.stroke(bird, with: .color(color(0x426DA7, 0xDAE9FF)), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
            }
        }
        .accessibilityHidden(true)
    }
}
