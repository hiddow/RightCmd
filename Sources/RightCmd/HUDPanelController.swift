import AppKit
import RightCmdCore
import SwiftUI

@MainActor
final class HUDPanelController {
    private let panel: NSPanel
    private let hostingView: NSHostingView<HUDView>

    var isVisible: Bool {
        panel.isVisible && panel.alphaValue > 0.01
    }

    init(controller: AppController) {
        let rootView = HUDView(controller: controller)
        let hostingView = NSHostingView(rootView: rootView)
        self.hostingView = hostingView

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 220),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.contentView = hostingView
        panel.alphaValue = 0

        self.panel = panel
    }

    func show() {
        hostingView.invalidateIntrinsicContentSize()
        let fitting = hostingView.fittingSize
        let width = min(max(fitting.width, 320), 860)
        let height = min(max(fitting.height, 110), 520)

        let screen = currentMouseScreen() ?? NSScreen.main ?? NSScreen.screens.first
        if let visibleFrame = screen?.visibleFrame {
            let originX = visibleFrame.midX - width / 2
            let originY = visibleFrame.minY + max(48, (visibleFrame.height - height) * 0.28)
            panel.setFrame(NSRect(x: originX, y: originY, width: width, height: height), display: true)
        }

        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            panel.animator().alphaValue = 1
        }
    }

    func hide() {
        guard panel.isVisible else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.08
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.panel.alphaValue <= 0.01 else { return }
                self.panel.orderOut(nil)
            }
        })
    }

    private func currentMouseScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
    }
}

private struct HUDView: View {
    @ObservedObject var controller: AppController

    private let columns = [
        GridItem(.adaptive(minimum: 136, maximum: 176), spacing: 10)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(controller.config.triggerKey.shortSymbol)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.accentColor.opacity(0.22))
                    .foregroundStyle(Color.accentColor)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                Text("按对应字母快速切换应用")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)

                Spacer()

                Text("\(controller.shortcutEntries.count) 个快捷键")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.tertiary)
            }

            if controller.shortcutEntries.isEmpty {
                Text("当前没有可切换的应用")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 16)
            } else {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                    ForEach(controller.shortcutEntries) { entry in
                        HUDCard(
                            entry: entry,
                            icon: controller.icon(for: entry),
                            isHighlighted: controller.highlightedKey == entry.key
                        )
                    }
                }
            }
        }
        .padding(16)
        .frame(minWidth: 420, maxWidth: 820)
        .background(VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
        )
    }
}

private struct HUDCard: View {
    let entry: ShortcutDisplayEntry
    let icon: NSImage
    let isHighlighted: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(entry.key.uppercased())
                .font(.system(size: 14, weight: .bold, design: .monospaced))
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isHighlighted ? Color.accentColor : Color.primary.opacity(0.10))
                )
                .foregroundStyle(isHighlighted ? Color.white : Color.primary)

            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 22, height: 22)
                .opacity(entry.isRunning ? 1.0 : 0.45)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(entry.appName)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if entry.isStatic {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(.orange)
                    }
                }

                if entry.additionalCount > 0 {
                    Text("+\(entry.additionalCount) 同首字母")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                } else if !entry.isRunning {
                    Text("按住启动")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                } else if entry.isActive {
                    Text("当前活跃")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.accentColor)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isHighlighted ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    isHighlighted ? Color.accentColor : (entry.isActive ? Color.accentColor.opacity(0.4) : Color.clear),
                    lineWidth: 1.2
                )
        )
    }
}

private struct VisualEffectBlur: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}
