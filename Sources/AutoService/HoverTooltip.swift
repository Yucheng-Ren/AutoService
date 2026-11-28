import AppKit
import SwiftUI

@MainActor
final class HoverTooltipStore: ObservableObject {
    @Published private(set) var item: HoverTooltipItem?

    private var activeSourceID: UUID?
    private var activeText = ""
    private var activeFrame = CGRect.zero
    private var pendingTask: Task<Void, Never>?
    private var clickMonitor: Any?

    init() {
        clickMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] event in
            self?.dismiss()
            return event
        }
    }

    func begin(sourceID: UUID, text: String, frame: CGRect) {
        activeSourceID = sourceID
        activeText = text
        activeFrame = frame
        pendingTask?.cancel()
        item = nil

        pendingTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled,
                  let self,
                  self.activeSourceID == sourceID,
                  self.activeFrame.width > 0,
                  self.activeFrame.height > 0
            else {
                return
            }

            self.item = HoverTooltipItem(
                sourceID: sourceID,
                text: self.activeText,
                frame: self.activeFrame
            )
        }
    }

    func update(sourceID: UUID, frame: CGRect) {
        if activeSourceID == sourceID {
            activeFrame = frame
        }

        guard item?.sourceID == sourceID else {
            return
        }

        item?.frame = frame
    }

    func end(sourceID: UUID) {
        guard activeSourceID == sourceID else {
            return
        }

        dismiss()
    }

    func dismiss() {
        pendingTask?.cancel()
        pendingTask = nil
        activeSourceID = nil
        activeText = ""
        activeFrame = .zero
        item = nil
    }
}

struct HoverTooltipItem: Equatable {
    var sourceID: UUID
    var text: String
    var frame: CGRect
}

struct HoverTooltipOverlay: View {
    @EnvironmentObject private var store: HoverTooltipStore

    var body: some View {
        GeometryReader { proxy in
            if let item = store.item {
                Text(item.text)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(.black.opacity(0.86))
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                    .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
                    .fixedSize()
                    .position(
                        x: horizontalPosition(for: item.frame, width: proxy.size.width),
                        y: verticalPosition(for: item.frame, height: proxy.size.height)
                    )
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.12), value: store.item)
    }

    private func horizontalPosition(for frame: CGRect, width: CGFloat) -> CGFloat {
        min(max(frame.midX, 100), max(width - 100, 100))
    }

    private func verticalPosition(for frame: CGRect, height: CGFloat) -> CGFloat {
        let above = frame.minY - 20
        return above - 14 > 0 ? above : min(frame.maxY + 20, height - 14)
    }
}

extension View {
    func hoverTip(_ text: String) -> some View {
        modifier(HoverTooltipModifier(text: text))
    }
}

private struct HoverTooltipModifier: ViewModifier {
    @EnvironmentObject private var store: HoverTooltipStore
    @State private var sourceID = UUID()
    @State private var frame = CGRect.zero

    let text: String

    func body(content: Content) -> some View {
        content
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: HoverTooltipFramePreferenceKey.self,
                        value: proxy.frame(in: .named(HoverTooltipCoordinateSpace.name))
                    )
                }
            }
            .onPreferenceChange(HoverTooltipFramePreferenceKey.self) { newFrame in
                frame = newFrame
                store.update(sourceID: sourceID, frame: newFrame)
            }
            .onHover { hovering in
                if hovering {
                    store.begin(sourceID: sourceID, text: text, frame: frame)
                } else {
                    store.end(sourceID: sourceID)
                }
            }
            .simultaneousGesture(
                TapGesture().onEnded {
                    store.dismiss()
                }
            )
            .onDisappear {
                store.end(sourceID: sourceID)
            }
    }
}

private enum HoverTooltipCoordinateSpace {
    static let name = "AutoServiceHoverTooltipCoordinateSpace"
}

private struct HoverTooltipFramePreferenceKey: PreferenceKey {
    static var defaultValue: CGRect { .zero }

    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        value = nextValue()
    }
}

extension View {
    func autoServiceTooltipCoordinateSpace() -> some View {
        coordinateSpace(name: HoverTooltipCoordinateSpace.name)
    }
}
