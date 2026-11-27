import AppKit
import QuartzCore
import RightCmdCore
import SwiftUI

@MainActor
final class HUDPanelController {
    private static let glassCornerRadius: CGFloat = 24
    private static let legacyCornerRadius: CGFloat = 18
    private static let outerPadding: CGFloat = 16
    private static let cardWidth: CGFloat = 166
    private static let gridSpacing: CGFloat = 10
    private static let minPanelWidth: CGFloat = 420

    private let controller: AppController
    private let panel: NSPanel
    private let hostingView: NSHostingView<HUDView>
    private let glassView: NSView?
    private let usesSystemGlass: Bool

    var isVisible: Bool {
        panel.isVisible && panel.alphaValue > 0.01
    }

    init(controller: AppController) {
        self.controller = controller

        let usesGlass: Bool
        if #available(macOS 26.0, *) {
            usesGlass = true
        } else {
            usesGlass = false
        }
        self.usesSystemGlass = usesGlass

        let initialView = HUDView(
            controller: controller,
            usesSystemGlass: usesGlass,
            outerCornerRadius: usesGlass ? Self.glassCornerRadius : Self.legacyCornerRadius,
            columnCount: 4,
            contentWidth: 726,
            maxBodyHeight: 540
        )
        let hostingView = NSHostingView(rootView: initialView)
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.autoresizingMask = [.width, .height]
        self.hostingView = hostingView

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 726, height: 220),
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
        panel.alphaValue = 0

        if #available(macOS 26.0, *) {
            let effectView = NSGlassEffectView(frame: NSRect(x: 0, y: 0, width: 726, height: 220))
            effectView.style = .regular
            effectView.cornerRadius = Self.glassCornerRadius
            effectView.autoresizingMask = [.width, .height]
            hostingView.frame = effectView.bounds
            effectView.contentView = hostingView
            panel.contentView = effectView
            self.glassView = effectView
        } else {
            panel.contentView = hostingView
            self.glassView = nil
        }

        self.panel = panel
    }

    func show() {
        updatePanelLayout(centerOnCurrentScreen: true)

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = reduceMotion ? 0.08 : 0.14
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
    }

    func refreshLayoutIfVisible() {
        guard panel.isVisible else { return }
        updatePanelLayout(centerOnCurrentScreen: false)
    }

    func hide() {
        guard panel.isVisible else { return }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = reduceMotion ? 0.06 : 0.10
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.panel.alphaValue <= 0.01 else { return }
                self.panel.orderOut(nil)
            }
        })
    }

    private func updatePanelLayout(centerOnCurrentScreen: Bool) {
        let screen = centerOnCurrentScreen
            ? (currentMouseScreen() ?? NSScreen.main ?? NSScreen.screens.first)
            : (panel.screen ?? currentMouseScreen() ?? NSScreen.main ?? NSScreen.screens.first)
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let maxPanelWidth = max(Self.minPanelWidth, visibleFrame.width - 80)
        let maxColumnsAllowed = max(
            1,
            Int(floor((maxPanelWidth - Self.outerPadding * 2 + Self.gridSpacing) / (Self.cardWidth + Self.gridSpacing)))
        )

        let count = controller.shortcutEntries.count
        let desiredColumns: Int
        switch count {
        case 0...2: desiredColumns = 2
        case 3: desiredColumns = 3
        case 4...12: desiredColumns = 4
        default: desiredColumns = 5
        }
        let columnCount = min(desiredColumns, maxColumnsAllowed)

        let gridWidth = Self.outerPadding * 2
            + CGFloat(columnCount) * Self.cardWidth
            + CGFloat(max(0, columnCount - 1)) * Self.gridSpacing
        let targetWidth = min(maxPanelWidth, max(Self.minPanelWidth, gridWidth))
        let maxPanelHeight = max(220, floor(visibleFrame.height * 0.72))
        let maxBodyHeight = max(140, maxPanelHeight - 72)

        hostingView.rootView = HUDView(
            controller: controller,
            usesSystemGlass: usesSystemGlass,
            outerCornerRadius: usesSystemGlass ? Self.glassCornerRadius : Self.legacyCornerRadius,
            columnCount: columnCount,
            contentWidth: targetWidth,
            maxBodyHeight: maxBodyHeight
        )
        hostingView.invalidateIntrinsicContentSize()
        hostingView.frame = NSRect(x: 0, y: 0, width: targetWidth, height: maxPanelHeight)
        hostingView.layoutSubtreeIfNeeded()

        let fitting = hostingView.fittingSize
        let width = ceil(targetWidth)
        let height = ceil(min(max(fitting.height, 110), maxPanelHeight))

        let originX = visibleFrame.midX - width / 2
        let originY = visibleFrame.minY + max(48, (visibleFrame.height - height) * 0.28)
        let frame = NSRect(x: originX, y: originY, width: width, height: height)

        panel.setFrame(frame, display: true)
        let bounds = NSRect(origin: .zero, size: frame.size)
        glassView?.frame = bounds
        hostingView.frame = bounds
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.invalidateShadow()
    }

    private func currentMouseScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
    }
}

private struct HUDView: View {
    @ObservedObject var controller: AppController
    let usesSystemGlass: Bool
    let outerCornerRadius: CGFloat
    let columnCount: Int
    let contentWidth: CGFloat
    let maxBodyHeight: CGFloat

    private let outerPadding: CGFloat = 16
    private let cardWidth: CGFloat = 166
    private let gridSpacing: CGFloat = 10

    private var rows: [[ShortcutDisplayEntry]] {
        let entries = controller.shortcutEntries
        guard !entries.isEmpty else { return [] }
        let strideSize = max(1, columnCount)
        var result: [[ShortcutDisplayEntry]] = []
        var index = 0
        while index < entries.count {
            let end = min(index + strideSize, entries.count)
            result.append(Array(entries[index..<end]))
            index = end
        }
        return result
    }

    var body: some View {
        hudContent
            .padding(outerPadding)
            .frame(width: contentWidth, alignment: .leading)
            .modifier(HUDContainerSurfaceModifier(
                usesSystemGlass: usesSystemGlass,
                cornerRadius: outerCornerRadius
            ))
    }

    private var hudContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(controller.config.triggerKey.shortSymbol)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(Color.accentColor.opacity(0.20), in: Capsule())
                    .foregroundStyle(Color.accentColor)

                Text("按对应字母快速切换应用")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)

                Spacer()

                Text("\(controller.shortcutEntries.count) 个快捷键")
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 2)

            if rows.isEmpty {
                Label("当前没有可切换的应用", systemImage: "keyboard")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 18)
            } else {
                let gridStack = VStack(alignment: .leading, spacing: gridSpacing) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        HStack(spacing: gridSpacing) {
                            ForEach(row) { entry in
                                HUDCard(
                                    entry: entry,
                                    icon: controller.icon(for: entry),
                                    isHighlighted: controller.highlightedKey == entry.key
                                )
                                .frame(width: cardWidth)
                            }
                        }
                    }
                }

                // Estimate row height (46pt card + spacing); only wrap in ScrollView if exceeding viewport budget.
                let estimatedHeight = CGFloat(rows.count) * 48 + CGFloat(max(0, rows.count - 1)) * gridSpacing
                if estimatedHeight > maxBodyHeight {
                    ScrollView(.vertical, showsIndicators: false) {
                        gridStack
                    }
                    .frame(maxHeight: maxBodyHeight)
                } else {
                    gridStack
                }
            }
        }
    }
}

private struct HUDContainerSurfaceModifier: ViewModifier {
    let usesSystemGlass: Bool
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if usesSystemGlass, #available(macOS 26.0, *) {
            // The outer NSGlassEffectView renders the Liquid Glass material and specular rim.
            // Declare the matching container shape so inner cards adopt concentric geometry.
            content
                .containerShape(shape)
        } else {
            content
                .background(VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow))
                .clipShape(shape)
                .overlay(
                    shape.strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
                )
        }
    }
}

private struct HUDCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    let entry: ShortcutDisplayEntry
    let icon: NSImage
    let isHighlighted: Bool

    var body: some View {
        HStack(spacing: 9) {
            Text(entry.key.uppercased())
                .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(keycapFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(keycapBorder, lineWidth: 0.75)
                )
                .foregroundStyle(isHighlighted ? Color.white : Color.primary)

            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 24, height: 24)
                .opacity(entry.isRunning ? 1.0 : 0.45)

            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 4) {
                    Text(entry.appName)
                        .font(.system(size: 12.5, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if entry.isStatic {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.orange)
                    }
                }

                if entry.additionalCount > 0 {
                    Text("+\(entry.additionalCount) 同首字母")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                } else if !entry.isRunning {
                    Text("按住启动")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                } else if entry.isActive {
                    Text("当前活跃")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .frame(minHeight: 42)
        .modifier(HUDCardSurfaceModifier(
            fill: cardFill,
            border: cardBorder,
            lineWidth: isHighlighted ? 1.25 : 1
        ))
        .animation(reduceMotion ? nil : .snappy(duration: 0.14), value: isHighlighted)
    }

    private var keycapFill: Color {
        if isHighlighted {
            return Color.accentColor
        }
        return Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.08)
    }

    private var keycapBorder: Color {
        if isHighlighted {
            return Color.clear
        }
        return Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.10)
    }

    private var cardFill: Color {
        if isHighlighted {
            return Color.accentColor.opacity(colorScheme == .dark ? 0.24 : 0.16)
        }
        return Color.primary.opacity(colorScheme == .dark ? 0.075 : 0.045)
    }

    private var cardBorder: Color {
        if isHighlighted {
            return Color.accentColor.opacity(0.85)
        }
        if entry.isActive {
            return Color.accentColor.opacity(0.45)
        }
        return Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.06)
    }
}

private struct HUDCardSurfaceModifier: ViewModifier {
    let fill: Color
    let border: Color
    let lineWidth: CGFloat

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            let shape = ConcentricRectangle(corners: .concentric(minimum: .fixed(11)), isUniform: true)
            content
                .background(fill, in: shape)
                .overlay(
                    shape
                        .stroke(border, lineWidth: lineWidth)
                        .padding(lineWidth / 2)
                )
        } else {
            let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
            content
                .background(shape.fill(fill))
                .overlay(shape.strokeBorder(border, lineWidth: lineWidth))
        }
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
