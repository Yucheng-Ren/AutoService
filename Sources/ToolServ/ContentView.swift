import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: ServiceStore
    @State private var editor: ServiceEditorState?
    @State private var editorError: String?

    var body: some View {
        Group {
            if editor != nil {
                editorContent
            } else {
                dashboardContent
            }
        }
        .toolServTooltipCoordinateSpace()
        .overlay {
            HoverTooltipOverlay()
        }
    }

    private var dashboardContent: some View {
        VStack(spacing: 0) {
            header
            Divider()

            if store.services.isEmpty {
                emptyState
            } else {
                serviceList
            }

            Divider()
            footer
        }
        .frame(width: 440)
        .frame(minHeight: 320)
    }

    private var editorContent: some View {
        ServiceEditorView(
            title: editor?.title ?? "Service",
            draft: Binding(
                get: { editor?.draft ?? ServiceDraft() },
                set: { newValue in
                    guard var current = editor else {
                        return
                    }

                    current.draft = newValue
                    editor = current
                }
            ),
            errorMessage: editorError,
            isBusy: store.isBusy,
            onCancel: closeEditor,
            onSave: saveEditor
        )
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("ToolServ")
                    .font(.headline)
                Text("\(store.activeCount) active of \(store.services.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                showAddService()
            } label: {
                Label("Add Service", systemImage: "plus")
            }
            .hoverTip("Add a local service")

            Button {
                store.loadConfig()
                store.refresh()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .hoverTip("Reload services and refresh status")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Spacer(minLength: 16)

            Image(systemName: "wrench.and.screwdriver")
                .font(.system(size: 34, weight: .regular))
                .foregroundStyle(.secondary)

            VStack(spacing: 4) {
                Text("No Services")
                    .font(.headline)
                Text("Add your first local service.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }

            Button {
                showAddService()
            } label: {
                Label("Add Service", systemImage: "plus")
            }
            .hoverTip("Add a local service")

            Spacer(minLength: 16)
        }
        .padding(20)
    }

    private var serviceList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(store.services) { service in
                    ServiceRow(
                        service: service,
                        runtime: store.runtimes[service.id],
                        isBusy: store.isBusy,
                        onEdit: {
                            showEditService(service)
                        },
                        onDelete: {
                            store.deleteService(service)
                        }
                    )
                    .environmentObject(store)

                    if service.id != store.services.last?.id {
                        Divider()
                            .padding(.leading, 14)
                    }
                }
            }
        }
        .frame(maxHeight: 420)
    }

    private var footer: some View {
        VStack(spacing: 8) {
            if let message = store.message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }

            HStack(spacing: 10) {
                Button {
                    store.openLogs()
                } label: {
                    Label("Logs", systemImage: "folder")
                }
                .hoverTip("Open logs directory")

                Spacer()

                Button("Quit") {
                    store.quit()
                }
                .hoverTip("Quit ToolServ")
            }
            .buttonStyle(.borderless)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func showAddService() {
        editor = ServiceEditorState(originalID: nil, draft: ServiceDraft())
        editorError = nil
    }

    private func showEditService(_ service: ServiceDefinition) {
        editor = ServiceEditorState(originalID: service.id, draft: ServiceDraft(service: service))
        editorError = nil
    }

    private func closeEditor() {
        editor = nil
        editorError = nil
    }

    private func saveEditor() {
        guard let editor else {
            return
        }

        do {
            try store.saveDraft(editor.draft, replacing: editor.originalID)
            closeEditor()
        } catch {
            editorError = error.localizedDescription
        }
    }
}

struct ServiceRow: View {
    @EnvironmentObject private var store: ServiceStore

    var service: ServiceDefinition
    var runtime: ServiceRuntime?
    var isBusy: Bool
    var onEdit: () -> Void = {}
    var onDelete: () -> Void = {}

    private var state: ServiceState {
        runtime?.state ?? .stopped
    }

    private var endpointURL: URL? {
        if let url = runtime?.endpointURL {
            return url
        }

        return service.resolvedEndpointURL
    }

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(statusColor)
                .frame(width: 9, height: 9)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(service.name)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)

                    if service.pythonVirtualEnv != nil {
                        Image(systemName: "terminal")
                            .foregroundStyle(.secondary)
                            .hoverTip("Uses Python virtual environment")
                    }

                    if service.autoStart {
                        Image(systemName: "power.circle.fill")
                            .foregroundStyle(.secondary)
                            .hoverTip("Starts at login")
                    }
                }

                Text(statusDetailText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Text(service.command)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                if let endpointURL {
                    Button {
                        store.openEndpoint(endpointURL)
                    } label: {
                        Label {
                            Text(endpointURL.absoluteString)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        } icon: {
                            Image(systemName: "link")
                        }
                    }
                    .font(.caption)
                    .buttonStyle(.plain)
                    .foregroundStyle(.blue)
                    .hoverTip("Open \(endpointURL.absoluteString)")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                Button {
                    store.startService(service)
                } label: {
                    Image(systemName: "play.fill")
                }
                .disabled(isBusy || state.isActive)
                .hoverTip("Start \(service.name)")

                Button {
                    store.stopService(service)
                } label: {
                    Image(systemName: "stop.fill")
                }
                .disabled(isBusy || !state.canStop)
                .hoverTip("Stop \(service.name)")

                Button {
                    store.restartService(service)
                } label: {
                    Image(systemName: "arrow.clockwise.circle")
                }
                .disabled(isBusy || state.isExternal)
                .hoverTip("Restart \(service.name)")

                Button(action: onEdit) {
                    Image(systemName: "pencil")
                }
                .accessibilityLabel("Edit \(service.name)")
                .help("Edit \(service.name)")

                Menu {
                    Button("Edit Service") {
                        onEdit()
                    }

                    Button("Delete Service", role: .destructive) {
                        onDelete()
                    }

                    Divider()

                    Button("Remove LaunchAgent") {
                        store.uninstallService(service)
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
            }
            .buttonStyle(.borderless)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var statusDetailText: String {
        var parts = [state.title]

        if let resourceUsage = runtime?.resourceUsage {
            parts.append(cpuText(resourceUsage.cpuPercent))
            parts.append("RAM \(memoryText(resourceUsage.memoryBytes))")
        }

        if let port = service.port {
            parts.append(":\(port)")
        }

        return parts.joined(separator: "  ")
    }

    private func cpuText(_ percent: Double) -> String {
        if percent > 0, percent < 0.1 {
            return "CPU <0.1%"
        }

        return String(format: "CPU %.1f%%", percent)
    }

    private func memoryText(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(
            fromByteCount: Int64(clamping: bytes),
            countStyle: .memory
        )
    }

    private var statusColor: Color {
        switch state {
        case .running:
            return .green
        case .external:
            return .orange
        case .loaded:
            return .blue
        case .stopped:
            return .secondary.opacity(0.55)
        case .failed:
            return .red
        }
    }
}

struct ServiceEditorState: Identifiable, Equatable {
    let id = UUID()
    var originalID: String?
    var draft: ServiceDraft

    var title: String {
        originalID == nil ? "Add Service" : "Edit Service"
    }
}
