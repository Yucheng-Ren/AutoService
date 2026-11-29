import AppKit
import SwiftUI

struct ServiceEditorView: View {
    let title: String
    @Binding var draft: ServiceDraft
    var isBusy: Bool
    var onBack: () -> Void
    var onCancel: () -> Void
    var onSave: () throws -> Void

    private enum Section: String, CaseIterable {
        case general = "General", network = "Network", environment = "Environment"
    }
    private enum Field { case name, command, port, endpoint, variables }
    @State private var section = Section.general
    @FocusState private var focusedField: Field?
    @State private var invalidField: Field?
    @State private var errorMessage: String?
    @State private var validationMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Button(action: onBack) {
                        Image(systemName: "chevron.backward")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(width: 30, height: 30)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Back to service list")
                    .help("Back to service list")
                    Text(title).font(.title3.weight(.semibold))
                    Spacer()
                }
                Picker("Configuration section", selection: $section) {
                    ForEach(Section.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch section {
                    case .general: general
                    case .network: network
                    case .environment: environment
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(section)
            .textFieldStyle(.roundedBorder)

            Divider()
            VStack(alignment: .leading, spacing: 6) {
                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.circle")
                        .font(.caption)
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                }
                HStack(spacing: 8) {
                    Spacer()
                    Button("Cancel", action: onCancel)
                        .keyboardShortcut(.cancelAction)
                    Button("Save", action: validateAndSave)
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut("s", modifiers: .command)
                        .disabled(isBusy)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
        }
        .onChange(of: draft) { _ in
            invalidField = nil
            validationMessage = nil
        }
    }

    @ViewBuilder private var general: some View {
        field("Service name", id: .name) {
            TextField("Python API", text: $draft.name)
                .focused($focusedField, equals: .name)
        }
        field("Launch command", id: .command) {
            TextField("python app.py", text: $draft.command, axis: .vertical)
                .lineLimit(1...3)
                .font(.system(.body, design: .monospaced))
                .focused($focusedField, equals: .command)
        }
        directoryField("Working directory", placeholder: "~/dev/api", path: $draft.workingDirectory)

        VStack(spacing: 8) {
            Toggle("Start at login", isOn: $draft.autoStart)
            Divider()
            Toggle("Restart on exit", isOn: $draft.keepAlive)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 9))
    }

    @ViewBuilder private var network: some View {
        field("Port", id: .port) {
            TextField("3000", text: $draft.port)
                .focused($focusedField, equals: .port)
                .frame(width: 100)
        }
        Text("Used to detect a running service and build its localhost link.")
            .font(.caption).foregroundStyle(.secondary)
        field("Endpoint URL", id: .endpoint) {
            TextField("http://localhost:3000", text: $draft.endpointURL)
                .focused($focusedField, equals: .endpoint)
        }
        Text("Set this to choose the address that opens from the menu bar.")
            .font(.caption).foregroundStyle(.secondary)
    }

    @ViewBuilder private var environment: some View {
        directoryField("Python virtual environment", placeholder: "~/dev/api/.venv", path: $draft.pythonVirtualEnv)
        field("Environment variables", id: .variables) {
            TextEditor(text: $draft.environmentText)
                .font(.system(.body, design: .monospaced))
                .padding(4)
                .frame(height: 104)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary) }
                .focused($focusedField, equals: .variables)
        }
        Text("Enter one KEY=value pair per line.")
            .font(.caption).foregroundStyle(.secondary)
    }

    private func field<Content: View>(_ label: String, id: Field? = nil,
                                      @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.subheadline.weight(.medium))
            content().accessibilityLabel(label)
            if let id, invalidField == id, let validationMessage {
                Label(validationMessage, systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    private func directoryField(_ label: String, placeholder: String, path: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.subheadline.weight(.medium))
            HStack(spacing: 8) {
                TextField(placeholder, text: path).accessibilityLabel(label)
                Button("Choose…") {
                    let panel = NSOpenPanel()
                    panel.title = label
                    panel.canChooseFiles = false
                    panel.canChooseDirectories = true
                    if panel.runModal() == .OK, let url = panel.url {
                        path.wrappedValue = url.path
                    }
                }
                .accessibilityLabel("Choose " + label.lowercased())
            }
        }
    }

    private func validateAndSave() {
        do {
            errorMessage = nil
            try onSave()
        } catch let error as ServiceDraftError {
            let field: Field
            switch error {
            case .missingName: section = .general; field = .name
            case .missingCommand: section = .general; field = .command
            case .invalidPort: section = .network; field = .port
            case .invalidEndpoint: section = .network; field = .endpoint
            case .invalidEnvironment: section = .environment; field = .variables
            }
            invalidField = field
            validationMessage = field == .variables ? "Enter one KEY=value pair per line." : error.localizedDescription
            DispatchQueue.main.async { focusedField = field }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
