import SwiftUI
import PipitCore

struct Editor: View {
    let work: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var widget: PipitCore.Widget
    @State private var rows: String
    @State private var source: String
    @State private var link: String
    @State private var errorText: String?
    @State private var showFields = false

    init(work: Workspace, widget: PipitCore.Widget) {
        self.work = work
        _widget = State(initialValue: widget)
        _rows = State(initialValue: widget.menu.joined(separator: "\n"))
        _source = State(initialValue: widget.source ?? "")
        _link = State(initialValue: widget.link ?? "")
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack { Text("Edit widget").font(.headline); Spacer() }
                .padding(.horizontal, 22).padding(.top, 18)
            Form {
                Section {
                    TextField("Name", text: $widget.name)
                    TextField("Menu bar", text: $widget.title).monospaced()
                    Picker("Refresh every", selection: $widget.interval) {
                        ForEach(Interval.allCases, id: \.self) { interval in
                            Text(interval == .minute ? "1 minute" : interval == .hour ? "1 hour" : interval.label)
                                .tag(interval)
                        }
                    }
                }
                Section("Menu items, one per line") {
                    TextEditor(text: $rows).font(.system(size: 13, design: .monospaced))
                        .scrollContentBackground(.hidden).frame(minHeight: 88)
                    Button("Available fields") { showFields.toggle() }
                        .popover(isPresented: $showFields, arrowEdge: .trailing) {
                            VStack(alignment: .leading, spacing: 9) {
                                Text("Fields").font(.headline)
                                ForEach(["{time}  {time12}  {time:Asia/Tokyo}", "{date}  {weekday}  {week}  {yearDay}",
                                         "{days:2030-01-01}  {since:2020-01-01}", "{day}  {month}  {year}  {daysLeft}",
                                         "{dayBar}  {yearBar}  {workday}  {workBar}", "{moon}  {phase}  {illumination}",
                                         "{battery}  {power}  {uptime}  {free}", "{json:current.value}  {round:items.0.price}"], id: \.self) {
                                    Text($0).monospaced().textSelection(.enabled)
                                }
                            }.padding(20)
                        }
                }
                Section {
                    TextField("JSON feed", text: $source, prompt: Text("Optional HTTPS address"))
                    TextField("Menu link", text: $link, prompt: Text("Optional HTTPS address"))
                }
            }.formStyle(.grouped)
            Divider()
            HStack {
                if let errorText { Text(errorText).font(.callout).foregroundStyle(.red).lineLimit(2) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Preview") { apply() }.keyboardShortcut(.defaultAction)
            }.padding(.horizontal, 20).padding(.vertical, 14)
        }.frame(width: 496, height: 494)
    }

    private func apply() {
        widget.name = widget.name.trimmingCharacters(in: .whitespacesAndNewlines)
        widget.menu = rows.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        widget.source = source.isEmpty ? nil : source
        widget.link = link.isEmpty ? nil : link
        do {
            work.revise(try widget.validated())
            dismiss()
        } catch { errorText = error.localizedDescription }
    }
}
