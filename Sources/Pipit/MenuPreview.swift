import SwiftUI
import PipitCore

struct MenuPreview: View {
    let output: Output
    let link: String?
    let refresh: () -> Void
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @State private var expanded = true
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { box in
            let width = box.size.width
            let strip = max(24, NSStatusBar.system.thickness)
            let crowded = width < 490
            let neighborWidth: CGFloat = crowded ? 126 : 180
            let font = NSFont.menuBarFont(ofSize: 0)
            let labelWidth = min(max(90, width - neighborWidth - 30), ceil((output.title as NSString).size(withAttributes: [.font:font]).width) + 22)
            let maxRow = output.rows.map { ($0 as NSString).size(withAttributes: [.font:NSFont.menuFont(ofSize: 0)]).width }.max() ?? 0
            let panelWidth = min(320, max(200, ceil(maxRow) + 36))
            let leading = max(12, min(width - neighborWidth - labelWidth, width - 12 - panelWidth))
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: [scheme.sky, scheme.horizon], startPoint: .top, endPoint: .bottom)
                HStack(spacing: 0) {
                    Spacer(minLength: 8)
                    Button {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.13)) { expanded.toggle() }
                    } label: {
                        Text(verbatim: output.title)
                            .lineLimit(1).font(Font(font)).monospacedDigit()
                            .frame(width: labelWidth, height: strip-4)
                            .foregroundStyle(scheme.ink)
                            .background(.white.opacity(expanded ? (scheme == .dark ? 0.14 : 0.48) : 0), in: RoundedRectangle(cornerRadius: 5))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).help(expanded ? "Close the menu" : "Show the menu")
                    HStack(spacing: 13) {
                        Image(systemName: "wifi")
                        Image(systemName: "switch.2")
                        TimelineView(.everyMinute) { timeline in
                            if crowded {
                                Text(timeline.date, format: .dateTime.hour().minute())
                            } else { Text(timeline.date, format: .dateTime.weekday().day().hour().minute()) }
                        }.monospacedDigit()
                    }.lineLimit(1).font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary.opacity(0.49)).frame(width: neighborWidth)
                        .accessibilityHidden(true)
                }.frame(height: strip).background(scheme == .light ? .white.opacity(opaque ? 1 : 0.45) : .black.opacity(opaque ? 1 : 0.28))
                if expanded {
                    menu(maxHeight: max(30,box.size.height - strip - 18), width: panelWidth)
                        .offset(x: leading, y: strip + 4).transition(.opacity)
                }
            }.clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.09)))
        }.onChange(of: output) { expanded = true }
        .accessibilityElement(children: .contain).accessibilityLabel("Menu bar preview")
    }

    private func menu(maxHeight: CGFloat, width: CGFloat) -> some View {
        let count = output.rows.count
        let height = min(CGFloat(count * 24) + (count > 1 ? 9 : 0) + 10, maxHeight)
        return ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(output.rows.indices, id: \.self) { i in
                    let row = output.rows[i]
                    if i == count - 1 {
                        if i != 0 {
                            Divider().padding(.horizontal, 7).frame(height: 9)
                        }
                        PreviewAction(text: row, action: refresh)
                    } else if i == count - 2, let link, let url = URL(string: link) {
                        PreviewAction(text: row) { NSWorkspace.shared.open(url) }.help(link)
                    } else {
                        Text(verbatim: row).foregroundStyle(.secondary).lineLimit(1).padding(.horizontal, 10)
                            .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                            .help(row)
                    }
                }
            }.padding(5)
        }
        .scrollBounceBehavior(.basedOnSize)
        .font(.system(size: 13)).monospacedDigit()
        .frame(width: width, height: height)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(scheme == .dark ? 0.19 : 0.62)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(.black.opacity(0.18), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.2), radius: 17, y: 8)
        .shadow(color: .black.opacity(0.09), radius: 2, y: 1)
    }
}

private struct PreviewAction: View {
    let text: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Text(verbatim: text).lineLimit(1).padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                .contentShape(Rectangle())
                .foregroundStyle(hover ? Color.white : Color.primary)
                .background(hover ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 4))
        }.buttonStyle(.plain).onHover { hover = $0 }
    }
}
