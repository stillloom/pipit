import SwiftUI
import PipitCore

struct ModelPicker: View {
    let options: [ModelOption]
    @Binding var model: String
    @State private var enteringID = false
    @State private var draft = ""

    private enum Choice: Hashable {
        case model(String)
        case other
    }

    var body: some View {
        Picker("Model", selection: Binding(get: { Choice.model(model) }, set: { choice in
            switch choice {
            case .model(let id): model = id
            case .other:
                draft = model
                enteringID = true
            }
        })) {
            ForEach(options) { option in
                Text(verbatim: option.title).tag(Choice.model(option.id))
            }
            Divider()
            Text("Other…").tag(Choice.other)
        }
        .pickerStyle(.menu)
        .alert("Use a Different Model", isPresented: $enteringID) {
            TextField("Model ID", text: $draft)
            Button("Cancel", role: .cancel) {}
            Button("Use Model") { model = trimmed }
                .disabled(trimmed.isEmpty)
        }
    }

    private var trimmed: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
}
