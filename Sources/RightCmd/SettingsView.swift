import AppKit
import RightCmdCore
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @ObservedObject var controller: AppController

    var body: some View {
        TabView {
            GeneralSettingsTab(controller: controller)
                .tabItem {
                    Label("通用", systemImage: "gearshape")
                }

            StaticBindingsTab(controller: controller)
                .tabItem {
                    Label("静态绑定", systemImage: "pin")
                }

            ShortcutPreviewTab(controller: controller)
                .tabItem {
                    Label("当前映射", systemImage: "keyboard")
                }
        }
        .padding(16)
        .frame(width: 600, height: 470)
    }
}

private struct GeneralSettingsTab: View {
    @ObservedObject var controller: AppController

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: controller.accessibilityGranted ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(controller.accessibilityGranted ? .green : .orange)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(controller.accessibilityGranted ? "辅助功能权限已授权" : "需要辅助功能（Accessibility）权限")
                            .font(.headline)
                        Text(controller.accessibilityGranted
                             ? (controller.eventTapActive ? "全局按键监听正常运行中" : "已授权，点击右侧刷新重新连接")
                             : "用于区分左右修饰键并拦截全局切换快捷键，授权后自动生效，无需重启。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if !controller.accessibilityGranted {
                        Button("前往授权") {
                            controller.requestAccessibilityPermission()
                        }
                        .buttonStyle(.borderedProminent)
                    } else if !controller.eventTapActive {
                        Button("重新启用") {
                            controller.checkPermissionAndStartTap()
                        }
                    }
                }
                .padding(.vertical, 4)
            }

            Section("核心切换") {
                Toggle("启用快捷键切换", isOn: $controller.config.isEnabled)

                Picker("触发键（修饰键）", selection: $controller.config.triggerKey) {
                    ForEach(TriggerKey.allCases) { key in
                        Text(key.displayName).tag(key)
                    }
                }

                Picker("再次按当前活跃应用快捷键时", selection: $controller.config.repeatPressBehavior) {
                    ForEach(RepeatPressBehavior.allCases) { behavior in
                        Text(behavior.displayName).tag(behavior)
                    }
                }
            }

            Section("长按 HUD 浮层") {
                Toggle("长按触发键时显示快捷键浮层", isOn: $controller.config.showHUD)

                if controller.config.showHUD {
                    HStack {
                        Text("显示延迟")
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
                            .frame(width: 56, alignment: .trailing)
                    }

                    HStack {
                        Text("快速按住并敲字母时会自动抑制浮层闪烁。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("切换 HUD 预览") {
                            controller.toggleHUDPreview()
                        }
                    }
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

                HStack {
                    Text(controller.configStore.fileURL.path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button("在访达中显示") {
                        controller.revealConfigInFinder()
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct StaticBindingsTab: View {
    @ObservedObject var controller: AppController

    private let availableKeys: [String] =
        (97...122).map { String(UnicodeScalar($0)!) } +
        (48...57).map { String(UnicodeScalar($0)!) }

    private var sortedBindings: [StaticBinding] {
        controller.config.staticBindings.values.sorted { $0.key < $1.key }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Toggle("静态绑定的应用未启动时自动打开", isOn: $controller.config.launchUnrunningStaticApps)
                Spacer()
            }

            GroupBox("添加或覆盖静态绑定") {
                HStack(spacing: 10) {
                    Picker("键位", selection: $controller.draftBindingKey) {
                        ForEach(availableKeys, id: \.self) { k in
                            Text("\(controller.config.triggerKey.shortSymbol) + \(k.uppercased())").tag(k)
                        }
                    }
                    .frame(width: 145)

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
                    .disabled(controller.draftRunningPID == -1)

                    Button("选择 .app...") {
                        pickAppFromFinder()
                    }
                }
                .padding(.vertical, 4)
            }

            if sortedBindings.isEmpty {
                ContentUnavailableView(
                    "暂无静态绑定",
                    systemImage: "pin.slash",
                    description: Text("静态绑定优先于首字母动态匹配，且可在应用未运行时自动启动。")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(sortedBindings) { binding in
                        HStack(spacing: 10) {
                            Text(binding.key.uppercased())
                                .font(.system(size: 13, weight: .bold, design: .monospaced))
                                .frame(width: 26, height: 26)
                                .background(Color.accentColor.opacity(0.16))
                                .foregroundStyle(Color.accentColor)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                            Image(nsImage: controller.icon(for: binding))
                                .resizable()
                                .frame(width: 22, height: 22)

                            VStack(alignment: .leading, spacing: 1) {
                                Text(binding.appName)
                                    .font(.system(size: 13, weight: .medium))
                                Text(binding.appPath.isEmpty ? binding.bundleIdentifier : binding.appPath)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }

                            Spacer()

                            Button(role: .destructive) {
                                controller.removeStaticBinding(forKey: binding.key)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                        .padding(.vertical, 2)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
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

private struct ShortcutPreviewTab: View {
    @ObservedObject var controller: AppController

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("当前生效映射（触发键：\(controller.config.triggerKey.displayName)）")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("刷新") {
                    controller.appTracker.refreshRunningApps()
                }
            }

            if controller.shortcutEntries.isEmpty {
                ContentUnavailableView(
                    "暂无可用映射",
                    systemImage: "keyboard",
                    description: Text("打开任意应用或添加静态绑定后会显示在这里。")
                )
            } else {
                List(controller.shortcutEntries) { entry in
                    HStack(spacing: 10) {
                        Text("\(controller.config.triggerKey.shortSymbol) + \(entry.key.uppercased())")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.primary.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                        Image(nsImage: controller.icon(for: entry))
                            .resizable()
                            .frame(width: 20, height: 20)

                        VStack(alignment: .leading, spacing: 1) {
                            Text(entry.appName)
                                .font(.system(size: 13, weight: .medium))
                            if entry.candidateNames.count > 1 {
                                Text("轮换：\(entry.candidateNames.joined(separator: " / "))")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }

                        if entry.isStatic {
                            BadgeLabel(text: "静态", color: .orange)
                        } else {
                            BadgeLabel(text: "动态", color: .blue)
                        }

                        if entry.additionalCount > 0 {
                            BadgeLabel(text: "+\(entry.additionalCount) 轮换", color: .secondary)
                        }

                        if !entry.isRunning {
                            BadgeLabel(text: "未启动", color: .gray)
                        }

                        Spacer()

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
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
    }
}

private struct BadgeLabel: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.15))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }
}
