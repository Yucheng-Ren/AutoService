import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: ServiceStore
    @ObservedObject var navigation: DashboardNavigation
    @FocusState private var refreshHasFocus: Bool

    var body: some View {
        Group {
            if let editor = navigation.editor {
                editorContent(editor)
            } else {
                dashboardContent
            }
        }
        .autoServiceTooltipCoordinateSpace()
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
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture().onEnded {
            if refreshHasFocus { refreshHasFocus = false }
        })
    }

    private func editorContent(_ editor: ServiceEditorState) -> some View {
        ServiceEditorView(
            title: editor.title,
            draft: Binding(
                get: { navigation.editor?.draft ?? editor.draft },
                set: { navigation.editor?.draft = $0 }
            ),
            isBusy: store.isBusy,
            onBack: navigation.showList,
            onCancel: navigation.finishEditing,
            onSave: saveEditor
        )
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 36, height: 36)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Auto Start")
                    .font(.title3.weight(.semibold))
                Text("\(store.activeCount) of \(store.services.count) services active")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            Spacer()
            Button(action: store.refresh) {
                Image(systemName: "arrow.clockwise")
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focused($refreshHasFocus)
            .accessibilityLabel("Refresh services")
            .help("Refresh services")

            Button(action: showAddService) {
                Label("Add Service", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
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
                Text("Choose Add Service to configure your first service.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }

            Spacer(minLength: 16)
        }
        .padding(20)
    }

    private var serviceList: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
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

                }
            }
            .padding(12)
        }
        .frame(maxHeight: .infinity)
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
                .hoverTip("Quit Auto Start")
            }
            .buttonStyle(.borderless)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func showAddService() {
        navigation.edit(nil)
    }

    private func showEditService(_ service: ServiceDefinition) {
        navigation.edit(service)
    }

    private func saveEditor() throws {
        guard let editor = navigation.editor else {
            return
        }

        try store.saveDraft(editor.draft, replacing: editor.original)
        navigation.finishEditing()
    }
}

struct ServiceRow: View {
    @EnvironmentObject private var store: ServiceStore

    var service: ServiceDefinition
    var runtime: ServiceRuntime?
    var isBusy: Bool
    var onEdit: () -> Void = {}
    var onDelete: () -> Void = {}

    private var state: ServiceState? { runtime?.state }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(service.name)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                    .help(service.name)
                Spacer(minLength: 4)
                HStack(spacing: 5) {
                    Circle().fill(statusColor).frame(width: 6, height: 6)
                    Text(statusLabel).font(.caption.weight(.medium))
                }
                .fixedSize()
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(statusColor.opacity(0.13), in: Capsule())
            }

            if case .failed(let reason) = state {
                Text(reason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .help(reason)
            }

            HStack(spacing: 10) {
                if let pid { Text("PID \(pid, format: .number.grouping(.never))") }
                if let usage = runtime?.resourceUsage {
                    Text(cpuText(usage.cpuPercent))
                    Text("RAM \(memoryText(usage.memoryBytes))")
                }
                if let port = service.port { Text("Port \(port, format: .number.grouping(.never))") }
                Spacer(minLength: 0)
                if service.pythonVirtualEnv != nil {
                    Image(systemName: "terminal").help("Uses a Python virtual environment")
                        .accessibilityLabel("Python virtual environment")
                }
                if service.autoStart {
                    Image(systemName: "power.circle").help("Starts at login")
                        .accessibilityLabel("Starts at login")
                }
            }
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .lineLimit(1)

            HStack(spacing: 5) {
                if let url = runtime?.endpointURL ?? service.resolvedEndpointURL {
                    Button {
                        store.openEndpoint(url)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.up.right.square")
                            Text(url.absoluteString)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                    .help(url.absoluteString)
                }
                Spacer(minLength: 6)
                controls
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.62),
                    in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(0.09))
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder private var controls: some View {
        Toggle("Run \(service.name)", isOn: Binding(
            get: { state?.isActive == true },
            set: { shouldRun in
                if shouldRun {
                    store.startService(service)
                } else {
                    store.stopService(service)
                }
            }
        ))
        .toggleStyle(.switch)
        .controlSize(.small)
        .labelsHidden()
        .accessibilityLabel("Run \(service.name)")
        .disabled(isBusy || state == nil || state?.isExternal == true)
        .help("Start or stop \(service.name)")

        actionButton("Restart", icon: "arrow.clockwise") { store.restartService(service) }
            .disabled(isBusy || state == nil || state?.isExternal == true)
        Menu {
            Button(action: onEdit) { Label("Edit Service", systemImage: "pencil") }
            Divider()
            if let state, !state.isActive && state.canStop {
                Button("Stop Service") { store.stopService(service) }
                    .disabled(isBusy)
                Divider()
            }
            Button("Remove LaunchAgent") { store.uninstallService(service) }
                .disabled(isBusy)
            Button("Delete Service", role: .destructive, action: onDelete)
                .disabled(isBusy)
        } label: {
            Image(systemName: "ellipsis")
                .frame(width: 24, height: 22)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("More actions for \(service.name)")
        .help("More actions")
    }

    private func actionButton(_ label: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .medium))
                .frame(width: 26, height: 22)
                .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label) \(service.name)")
        .help("\(label) \(service.name)")
    }

    private var pid: Int? {
        switch state {
        case .running(let pid): pid
        case .external(let pid): pid
        default: nil
        }
    }

    private var statusLabel: String {
        switch state {
        case .running: "Running"
        case .external: "External"
        case .loaded: "Loaded"
        case .stopped: "Stopped"
        case .failed: "Failed"
        case nil: "Checking…"
        }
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
        case .stopped, nil:
            return .secondary
        case .failed:
            return .red
        }
    }
}

struct ServiceEditorState: Identifiable, Equatable {
    let id = UUID()
    var original: ServiceDefinition?
    var draft: ServiceDraft

    var title: String {
        original == nil ? "Add Service" : "Edit Service"
    }
}

@MainActor
final class DashboardNavigation: ObservableObject {
    @Published var editor: ServiceEditorState?
    // A nil key represents the new-service form.
    private var drafts: [String?: ServiceEditorState] = [:]

    func edit(_ service: ServiceDefinition?) {
        editor = drafts.removeValue(forKey: service?.id) ?? ServiceEditorState(
            original: service,
            draft: service.map(ServiceDraft.init(service:)) ?? ServiceDraft()
        )
    }

    func showList() {
        guard let editor else { return }
        let originalDraft = editor.original.map(ServiceDraft.init(service:)) ?? ServiceDraft()
        if editor.draft != originalDraft {
            drafts[editor.original?.id] = editor
        }
        finishEditing()
    }

    func finishEditing() {
        editor = nil
    }
}
