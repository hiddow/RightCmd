import AppKit
import RightCmdCore
import SwiftUI
import UniformTypeIdentifiers

enum SettingsTabKind: Int, CaseIterable {
    case general
    case staticBindings
    case shortcutPreview

    var identifier: String {
        switch self {
        case .general: return "general"
        case .staticBindings: return "staticBindings"
        case .shortcutPreview: return "shortcutPreview"
        }
    }

    var title: String {
        switch self {
        case .general: return "通用"
        case .staticBindings: return "静态绑定"
        case .shortcutPreview: return "当前映射"
        }
    }

    var symbolName: String {
        switch self {
        case .general: return "gearshape"
        case .staticBindings: return "pin"
        case .shortcutPreview: return "keyboard"
        }
    }
}

@MainActor
final class SettingsTabViewController: NSTabViewController {
    init(controller: AppController) {
        super.init(nibName: nil, bundle: nil)
        tabStyle = .toolbar
        transitionOptions = []

        addTab(kind: .general, rootView: GeneralSettingsTab(controller: controller))
        addTab(kind: .staticBindings, rootView: StaticBindingsTab(controller: controller))
        addTab(kind: .shortcutPreview, rootView: ShortcutPreviewTab(controller: controller))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var selectedTabViewItemIndex: Int {
        didSet {
            syncWindowTitle()
        }
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        syncWindowTitle()
    }

    private func addTab<V: View>(kind: SettingsTabKind, rootView: V) {
        let hosting = NSHostingController(rootView: rootView)
        hosting.sizingOptions = []
        hosting.title = kind.title

        let item = NSTabViewItem(viewController: hosting)
        item.identifier = kind.identifier
        item.label = kind.title
        item.image = makeToolbarIcon(symbolName: kind.symbolName, accessibilityDescription: kind.title)
        addTabViewItem(item)
    }

    /// Renders the SF Symbol centered inside a uniform optical canvas so tall symbols
    /// (such as `pin`) keep balanced breathing room inside preference toolbar selection pills.
    private func makeToolbarIcon(symbolName: String, accessibilityDescription: String) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 16.5, weight: .regular)
        guard let symbol = NSImage(systemSymbolName: symbolName, accessibilityDescription: accessibilityDescription)?
            .withSymbolConfiguration(config) else {
            return nil
        }

        let canvasSize = NSSize(width: 28, height: 26)
        let image = NSImage(size: canvasSize, flipped: false) { bounds in
            let symbolSize = symbol.size
            let drawRect = NSRect(
                x: (bounds.width - symbolSize.width) / 2,
                y: (bounds.height - symbolSize.height) / 2 - 0.5,
                width: symbolSize.width,
                height: symbolSize.height
            )
            symbol.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = accessibilityDescription
        return image
    }

    private func syncWindowTitle() {
        guard selectedTabViewItemIndex >= 0, selectedTabViewItemIndex < tabViewItems.count else {
            return
        }
        view.window?.title = tabViewItems[selectedTabViewItemIndex].label
    }
}

struct GeneralSettingsTab: View {
    @ObservedObject var controller: AppController

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: controller.accessibilityGranted ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 24))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(controller.accessibilityGranted ? .green : .orange)
                        .frame(width: 28)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(controller.accessibilityGranted ? "辅助功能权限已授权" : "需要辅助功能权限")
                            .font(.headline)
                        Text(controller.accessibilityGranted
                             ? (controller.eventTapActive ? "全局按键监听正常运行中" : "已授权，点击右侧按钮重新启用监听")
                             : "用于区分左右修饰键并拦截全局切换快捷键，授权后自动生效。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 12)

                    if !controller.accessibilityGranted {
                        Button("前往授权") {
                            controller.requestAccessibilityPermission()
                        }
                        .buttonStyle(.borderedProminent)
                    } else if !controller.eventTapActive {
                        Button("重新启用") {
                            controller.checkPermissionAndStartTap()
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.vertical, 2)
            }

            Section("核心切换") {
                Toggle("启用快捷键切换", isOn: $controller.config.isEnabled)

                Picker("触发键", selection: $controller.config.triggerKey) {
                    ForEach(TriggerKey.allCases) { key in
                        Text(key.displayName).tag(key)
                    }
                }

                Picker("再次按当前活跃应用时", selection: $controller.config.repeatPressBehavior) {
                    ForEach(RepeatPressBehavior.allCases) { behavior in
                        Text(behavior.displayName).tag(behavior)
                    }
                }
            }

            Section {
                Toggle("长按触发键时显示快捷键浮层", isOn: $controller.config.showHUD)

                if controller.config.showHUD {
                    LabeledContent("显示延迟") {
                        HStack(spacing: 10) {
                            Slider(
                                value: Binding(
                                    get: { Double(controller.config.hudDelayMs) },
                                    set: { controller.config.hudDelayMs = Int($0.rounded()) }
                                ),
                                in: 0...800,
                                step: 20
                            )
                            Text("\(controller.config.hudDelayMs) ms")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 54, alignment: .trailing)
                        }
                    }

                    LabeledContent("浮层预览") {
                        Button("切换 HUD 预览") {
                            controller.toggleHUDPreview()
                        }
                    }
                }
            } header: {
                Text("长按 HUD 浮层")
            } footer: {
                if controller.config.showHUD {
                    Text("快速按住触发键并敲击字母时会自动抑制浮层闪烁。")
                }
            }

            Section("系统与配置") {
                Toggle(
                    "登录时自动启动",
                    isOn: Binding(
                        get: { controller.launchAtLogin },
                        set: { controller.setLaunchAtLogin($0) }
                    )
                )

                if let error = controller.launchAtLoginError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                LabeledContent("配置文件") {
                    HStack(spacing: 10) {
                        Text(controller.configStore.fileURL.path)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)

                        Button("在访达中显示") {
                            controller.revealConfigInFinder()
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .modifier(ModernScrollEdgeModifier())
    }
}

struct StaticBindingsTab: View {
    @ObservedObject var controller: AppController

    private let availableKeys: [String] =
        (97...122).map { String(UnicodeScalar($0)!) } +
        (48...57).map { String(UnicodeScalar($0)!) }

    private var sortedBindings: [StaticBinding] {
        controller.config.staticBindings.values.sorted { $0.key < $1.key }
    }

    var body: some View {
        Form {
            Section {
                Toggle("静态绑定的应用未启动时自动打开", isOn: $controller.config.launchUnrunningStaticApps)
            } header: {
                Text("启动行为")
            } footer: {
                Text("静态绑定优先于首字母动态匹配，可在目标应用未运行时自动启动。")
            }

            Section("添加或覆盖静态绑定") {
                Picker("快捷键", selection: $controller.draftBindingKey) {
                    ForEach(availableKeys, id: \.self) { key in
                        Text("\(controller.config.triggerKey.shortSymbol) + \(key.uppercased())").tag(key)
                    }
                }

                LabeledContent("目标应用") {
                    HStack(spacing: 8) {
                        Picker("运行中应用", selection: $controller.draftRunningPID) {
                            Text("选择运行中的应用...").tag(Int32(-1))
                            ForEach(controller.runningApps) { app in
                                Text(app.localizedName).tag(app.pid)
                            }
                        }
                        .labelsHidden()

                        Button("绑定") {
                            if let app = controller.runningApps.first(where: { $0.pid == controller.draftRunningPID }) {
                                controller.setStaticBinding(key: controller.draftBindingKey, appInfo: app)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(controller.draftRunningPID == -1)

                        Button("选取 .app…") {
                            pickAppFromFinder()
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }

            Section("已绑定的快捷键（\(sortedBindings.count)）") {
                if sortedBindings.isEmpty {
                    ContentUnavailableView(
                        "暂无静态绑定",
                        systemImage: "pin.slash",
                        description: Text("在上方选择快捷键与目标应用即可创建固定映射。")
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                } else {
                    ForEach(sortedBindings) { binding in
                        HStack(spacing: 10) {
                            ShortcutKeycap(
                                text: binding.key.uppercased(),
                                emphasized: true,
                                fixedSquare: true
                            )

                            Image(nsImage: controller.icon(for: binding))
                                .resizable()
                                .interpolation(.high)
                                .frame(width: 24, height: 24)

                            VStack(alignment: .leading, spacing: 1.5) {
                                Text(binding.appName)
                                    .font(.body.weight(.medium))
                                Text(binding.appPath.isEmpty ? binding.bundleIdentifier : binding.appPath)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }

                            Spacer(minLength: 8)

                            Button(role: .destructive) {
                                controller.removeStaticBinding(forKey: binding.key)
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.borderless)
                            .help("移除此静态绑定")
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .modifier(ModernScrollEdgeModifier())
    }

    private func pickAppFromFinder() {
        let panel = NSOpenPanel()
        panel.title = "选择要绑定到 \(controller.config.triggerKey.shortSymbol) + \(controller.draftBindingKey.uppercased()) 的应用"
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true

        if panel.runModal() == .OK, let url = panel.url {
            controller.setStaticBinding(key: controller.draftBindingKey, appURL: url)
        }
    }
}

struct ShortcutPreviewTab: View {
    @ObservedObject var controller: AppController

    var body: some View {
        Form {
            Section {
                LabeledContent("当前触发键") {
                    HStack(spacing: 10) {
                        Text(controller.config.triggerKey.displayName)
                            .foregroundStyle(.secondary)

                        Button {
                            controller.appTracker.refreshRunningApps()
                        } label: {
                            Label("刷新", systemImage: "arrow.clockwise")
                        }
                    }
                }
            }

            Section("当前生效映射（\(controller.shortcutEntries.count)）") {
                if controller.shortcutEntries.isEmpty {
                    ContentUnavailableView(
                        "暂无可用映射",
                        systemImage: "keyboard",
                        description: Text("打开任意应用或添加静态绑定后会显示在这里。")
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                } else {
                    ForEach(controller.shortcutEntries) { entry in
                        HStack(spacing: 10) {
                            ShortcutKeycap(
                                text: "\(controller.config.triggerKey.shortSymbol) + \(entry.key.uppercased())",
                                emphasized: entry.isStatic,
                                fixedSquare: false
                            )

                            Image(nsImage: controller.icon(for: entry))
                                .resizable()
                                .interpolation(.high)
                                .frame(width: 22, height: 22)
                                .opacity(entry.isRunning ? 1.0 : 0.5)

                            VStack(alignment: .leading, spacing: 1.5) {
                                Text(entry.appName)
                                    .font(.body.weight(.medium))
                                if entry.candidateNames.count > 1 {
                                    Text("轮换：\(entry.candidateNames.joined(separator: " / "))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }

                            Spacer(minLength: 8)

                            HStack(spacing: 5) {
                                StatusPill(
                                    text: entry.isStatic ? "静态" : "动态",
                                    color: entry.isStatic ? .orange : .blue
                                )

                                if entry.additionalCount > 0 {
                                    StatusPill(text: "+\(entry.additionalCount)", color: .secondary)
                                }

                                if !entry.isRunning {
                                    StatusPill(text: "未启动", color: .secondary)
                                }
                            }

                            if !entry.isStatic,
                               let running = controller.runningApps.first(where: { $0.pid == entry.pid }) {
                                Button("固定") {
                                    controller.setStaticBinding(key: entry.key, appInfo: running)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .modifier(ModernScrollEdgeModifier())
    }
}

private struct ModernScrollEdgeModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
                .scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            content
        }
    }
}

private struct ShortcutKeycap: View {
    let text: String
    let emphasized: Bool
    let fixedSquare: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        Text(text)
            .font(.system(size: fixedSquare ? 13 : 11.5, weight: .semibold, design: .monospaced))
            .frame(minWidth: fixedSquare ? 26 : 56, minHeight: fixedSquare ? 26 : 22)
            .padding(.horizontal, fixedSquare ? 0 : 7)
            .background(
                shape.fill(emphasized ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.07))
            )
            .overlay(
                shape.strokeBorder(
                    emphasized ? Color.accentColor.opacity(0.28) : Color.primary.opacity(0.09),
                    lineWidth: 0.75
                )
            )
            .foregroundStyle(emphasized ? Color.accentColor : Color.primary)
    }
}

private struct StatusPill: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .medium))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(color.opacity(0.14), in: Capsule())
            .foregroundStyle(color)
    }
}
