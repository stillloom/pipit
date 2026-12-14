import SwiftUI
import PipitCore

extension Color {
    init(rgb: Int) {
        self.init(red: Double(rgb >> 16) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)
    }
    static let jade = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 47/255, green: 148/255, blue: 97/255, alpha: 1)
            : NSColor(srgbRed: 30/255, green: 123/255, blue: 78/255, alpha: 1)
    })
    static let field = Color(nsColor: .controlBackgroundColor)
    static let rule = Color(nsColor: .separatorColor)
}

extension ColorScheme {
    var sky: Color { Color(rgb: self == .light ? 0xd9e6f0 : 0x131b27) }
    var horizon: Color { Color(rgb: self == .light ? 0xf7e6d8 : 0x2b2027) }
    var ink: Color { self == .light ? .black.opacity(0.85) : .white.opacity(0.9) }
}

struct PipitMark: Shape {
    var angle = 0.0
    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        func around(_ x: CGFloat, _ y: CGFloat, _ degrees: Double) -> CGAffineTransform {
            CGAffineTransform(translationX: x, y: y).rotated(by: degrees * .pi / 180).translatedBy(x: -x, y: -y)
        }
        p.addRoundedRect(in: CGRect(x: 2, y: 16.75, width: 20, height: 1.5), cornerSize: CGSize(width: 0.75, height: 0.75))
        p.addEllipse(in: CGRect(x: 5.8, y: 8.9, width: 10.8, height: 7.4), transform: around(11.2, 12.6, -28))
        p.addEllipse(in: CGRect(x: 12.5, y: 5.3, width: 6.2, height: 6.2))
        p.addLines([.init(x:18.2,y:7.2),.init(x:21.8,y:8.6),.init(x:18.3,y:9.9)])
        p.closeSubpath()
        let transform = around(8.6, 14.2, angle)
        p.addLines([CGPoint(x:7.4,y:12.9),CGPoint(x:9.9,y:15.6),CGPoint(x:4,y:21.2),CGPoint(x:2.7,y:20)].map { $0.applying(transform) })
        p.closeSubpath()
        if rect.width >= 28 {
            let eye = Path(ellipseIn: CGRect(x: 15.85, y: 6.95, width: 1.5, height: 1.5))
            p = p.subtracting(eye)
        }
        return p.applying(CGAffineTransform(scaleX: rect.width / 24, y: rect.height / 24))
    }
}

struct WaitingBird: View {
    @Environment(\.accessibilityReduceMotion) var reduced
    var body: some View {
        Group {
            if reduced { PipitMark() }
            else {
                PipitMark().keyframeAnimator(initialValue: 0.0, repeating: true) { _, angle in
                    PipitMark(angle: angle)
                } keyframes: { _ in
                    CubicKeyframe(12, duration: 0.12)
                    CubicKeyframe(-4, duration: 0.14)
                    CubicKeyframe(8, duration: 0.12)
                    CubicKeyframe(0, duration: 0.16)
                    LinearKeyframe(0, duration: 0.9)
                }
            }
        }.frame(width: 18, height: 18).accessibilityHidden(true)
    }
}

struct Chip: View {
    var text: String
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Text(verbatim: text).font(Font(NSFont.menuBarFont(ofSize: 0))).monospacedDigit()
            .foregroundStyle(scheme.ink).lineLimit(1).padding(.horizontal, 8).frame(height: 22)
            .background(scheme.sky, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(0.1), lineWidth: 0.5))
            .accessibilityLabel("Shows \(text)")
    }
}

struct PaperButton: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorSchemeContrast) private var contrast
    var hover: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(RoundedRectangle(cornerRadius: 10))
            .background(Color.field, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(
                contrast == .increased ? .primary.opacity(0.5) : hover ? .primary.opacity(0.28) : Color.rule, lineWidth: 0.65))
            .shadow(color: .black.opacity(hover ? 0.07 : 0), radius: 6, y: 2)
            .scaleEffect(configuration.isPressed && !reduced ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct Note: View {
    var text: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.circle").foregroundStyle(.red)
            Text(text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }.font(.callout)
    }
}
