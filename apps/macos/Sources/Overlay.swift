import AppKit
import SwiftUI

@MainActor
final class OverlayModel: ObservableObject {
    enum Phase: Equatable { case hidden, listening, handsFree, working, message(String) }
    @Published var phase = Phase.hidden
    @Published var levels = [Float](repeating: 0, count: 14)

    func push(_ level: Float) {
        levels.removeFirst()
        levels.append(level)
    }
}

private struct OverlayView: View {
    @ObservedObject var model: OverlayModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack {
            Spacer()
            if model.phase != .hidden {
                HStack(spacing: 10) { content }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 36)
                    .background(Capsule().fill(.black.opacity(0.88)))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.18)))
                    .transition(.opacity)
            }
        }
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: model.phase)
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .hidden: EmptyView()
        case .listening: bars.accessibilityLabel("Listening")
        case .handsFree:
            Circle().fill(.red).frame(width: 8, height: 8)
            bars
            Text("Press the key to finish, Esc to cancel").foregroundStyle(.white.opacity(0.75))
        case .working:
            ProgressView().controlSize(.small).colorScheme(.dark)
        case .message(let text):
            Text(text).lineLimit(2)
        }
    }

    private var bars: some View {
        HStack(spacing: 3) {
            ForEach(model.levels.indices, id: \.self) { i in
                Capsule().fill(.white).frame(width: 3, height: 3 + CGFloat(model.levels[i]) * 19)
            }
        }
        .frame(height: 24)
        .animation(reduceMotion ? nil : .linear(duration: 0.08), value: model.levels)
    }
}

/// The small pill at the bottom of the screen. It never takes the focus from the app being typed into.
@MainActor
final class Overlay {
    let model = OverlayModel()
    private let panel: NSPanel
    private var hide: DispatchWorkItem?

    init() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 460, height: 70), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: OverlayView(model: model))
    }

    func show(_ phase: OverlayModel.Phase) {
        hide?.cancel()
        if phase == .listening { model.levels = model.levels.map { _ in 0 } }
        if phase != .hidden, model.phase == .hidden {
            let mouse = NSEvent.mouseLocation
            if let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main {
                let area = screen.visibleFrame
                panel.setFrameOrigin(NSPoint(x: area.midX - panel.frame.width / 2, y: area.minY + 12))
            }
            panel.orderFrontRegardless()
        }
        model.phase = phase
        var after: TimeInterval?
        if case .message = phase { after = 3 }
        if phase == .hidden { after = 0.2 }
        guard let after else { return }
        let work = DispatchWorkItem { [weak self] in
            self?.model.phase = .hidden
            self?.panel.orderOut(nil)
        }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + after, execute: work)
    }
}
