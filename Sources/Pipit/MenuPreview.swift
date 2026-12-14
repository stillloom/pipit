import SwiftUI
import PipitCore

struct MenuPreview: View {
    let output: WidgetMenuContent
    let refresh: () -> Void

    init(output: Output, link: String?, refresh: @escaping () -> Void) {
        self.init(menu: WidgetMenuContent(output: output, link: link), refresh: refresh)
    }

    init(menu: WidgetMenuContent, refresh: @escaping () -> Void) {
        self.output = menu
        self.refresh = refresh
    }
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
            let maxRow = output.rows.map { ($0.text as NSString).size(withAttributes: [.font:NSFont.menuFont(ofSize: 0)]).width }.max() ?? 0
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
                            .foregroundStyle(output.color.flatMap(NSColor.widgetColor).map(Color.init(nsColor:)) ?? scheme.ink)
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
        let height = min(output.rows.reduce(CGFloat(10)) { $0 + ($1.isSeparator ? 9 : 24) }, maxHeight)
        return ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(output.rows.indices, id: \.self) { i in
                    let row = output.rows[i]
                    if row.isSeparator {
                        Divider().padding(.horizontal, 7).frame(height: 9)
                    } else if !row.children.isEmpty {
                        Menu { NestedRows(rows: row.children, refresh: refresh) } label: {
                            Text(verbatim: row.text).lineLimit(1)
                        }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).tint(row.shade ?? .primary)
                        .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                        .overlay(alignment: .trailing) {
                            Image(systemName: "chevron.right").font(.caption).allowsHitTesting(false)
                        }
                        .padding(.horizontal, 10)
                    } else if row.refresh || row.link != nil {
                        PreviewAction(row: row) { row.activate(refresh) }.help(row.link?.absoluteString ?? row.text)
                    } else {
                        Text(verbatim: row.text).foregroundStyle(row.shade ?? .secondary).lineLimit(1).padding(.horizontal, 10)
                            .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                            .help(row.text)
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

private extension WidgetMenuContent.Row {
    var shade: Color? { color.flatMap(NSColor.widgetColor).map(Color.init(nsColor:)) }

    @MainActor func activate(_ refreshAction: () -> Void) {
        if let link { NSWorkspace.shared.open(link) }
        if refresh { refreshAction() }
    }
}

private struct NestedRows: View {
    let rows: [WidgetMenuContent.Row]
    let refresh: () -> Void

    var body: some View {
        ForEach(rows.indices, id: \.self) { index in
            let row = rows[index]
            if row.isSeparator { Divider() }
            else if !row.children.isEmpty {
                Menu(row.text) { NestedRows(rows: row.children, refresh: refresh) }
            } else if row.refresh || row.link != nil {
                Button(row.text) { row.activate(refresh) }
            } else { Text(verbatim: row.text) }
        }
    }
}

private struct PreviewAction: View {
    let row: WidgetMenuContent.Row
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Text(verbatim: row.text).lineLimit(1).padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                .contentShape(Rectangle())
                .foregroundStyle(hover ? Color.white : (row.shade ?? .primary))
                .background(hover ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 4))
        }.buttonStyle(.plain).onHover { hover = $0 }
    }
}
