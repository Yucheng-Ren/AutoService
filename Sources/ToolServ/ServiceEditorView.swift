import AppKit
import SwiftUI

struct ServiceEditorView: View {
    let title: String
    @Binding var draft: ServiceDraft
    var errorMessage: String?
    var isBusy: Bool
    var onCancel: () -> Void
    var onSave: () -> Void

    private var canSave: Bool {
        !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !draft.command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !isBusy
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    EditorField("Name") {
                        TextField("Python API", text: $draft.name)
                            .textFieldStyle(.roundedBorder)
                    }

                    EditorField("Command") {
                        TextField("python app.py", text: $draft.command)
                            .textFieldStyle(.roundedBorder)
                    }

                    EditorField("Working Directory") {
                        HStack(spacing: 8) {
                            TextField("~/dev/api", text: $draft.workingDirectory)
                                .textFieldStyle(.roundedBorder)

                            Button {
                                chooseWorkingDirectory()
                            } label: {
                                Image(systemName: "folder")
                            }
                            .hoverTip("Choose working directory")
                        }
                    }

                    EditorField("Python Virtual Env") {
                        HStack(spacing: 8) {
                            TextField("~/dev/api/.venv", text: $draft.pythonVirtualEnv)
                                .textFieldStyle(.roundedBorder)

                            Button {
                                choosePythonVirtualEnv()
                            } label: {
                                Image(systemName: "folder")
                            }
                            .hoverTip("Choose Python virtual environment")
                        }
                    }

                    EditorField("Endpoint URL") {
                        TextField("http://localhost:3000", text: $draft.endpointURL)
                            .textFieldStyle(.roundedBorder)
                    }

                    HStack(alignment: .top, spacing: 14) {
                        EditorField("Port") {
                            TextField("8000", text: $draft.port)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 96)
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Toggle("Start at login", isOn: $draft.autoStart)
                            Toggle("Keep alive", isOn: $draft.keepAlive)
                        }
                        .toggleStyle(.checkbox)
                        .padding(.top, 20)
                    }

                    EditorField("Environment") {
                        TextEditor(text: $draft.environmentText)
                            .font(.system(.body, design: .monospaced))
                            .frame(height: 86)
                            .overlay {
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(.quaternary)
                            }
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .textSelection(.enabled)
                    }
                }
                .padding(14)
            }
        }
        .frame(width: 440)
        .frame(minHeight: 430)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Button {
                onCancel()
            } label: {
                Image(systemName: "chevron.left")
            }
            .hoverTip("Back without saving")

            Text(title)
                .font(.headline)

            Spacer()

            Button {
                onSave()
            } label: {
                Label("Save", systemImage: "checkmark")
            }
            .disabled(!canSave)
            .hoverTip("Save service configuration")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private func chooseWorkingDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false

        if panel.runModal() == .OK, let url = panel.url {
            draft.workingDirectory = url.path
        }
    }

    private func choosePythonVirtualEnv() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false

        if panel.runModal() == .OK, let url = panel.url {
            draft.pythonVirtualEnv = url.path
        }
    }
}

private struct EditorField<Content: View>: View {
    var title: String
    @ViewBuilder var content: () -> Content

    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)

            content()
        }
    }
}
