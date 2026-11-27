import AppKit
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let controller = AppController()
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var cancellables: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupStatusItem()
        observeStateChanges()
        controller.start()

        if !controller.accessibilityGranted {
            openSettingsWindow()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.shutdown()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettingsWindow()
        return true
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
        updateStatusIcon()
    }

    private func observeStateChanges() {
        Publishers.CombineLatest3(
            controller.$accessibilityGranted,
            controller.$eventTapActive,
            controller.$config.map(\.isEnabled)
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _, _, _ in
            self?.updateStatusIcon()
        }
        .store(in: &cancellables)
    }

    private func updateStatusIcon() {
        guard let button = statusItem?.button else { return }
        let symbolName: String
        if !controller.accessibilityGranted {
            symbolName = "exclamationmark.triangle"
        } else if !controller.config.isEnabled {
            symbolName = "command.square"
        } else {
            symbolName = "command.square.fill"
        }
        let config = NSImage.SymbolConfiguration(pointSize: 15.5, weight: .regular)
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "RightCmd")?
            .withSymbolConfiguration(config)
        image?.isTemplate = true
        button.image = image
        button.toolTip = controller.accessibilityGranted
            ? "RightCmd（触发键：\(controller.config.triggerKey.displayName)）"
            : "RightCmd（需要辅助功能权限）"
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let statusTitle: String
        if !controller.accessibilityGranted {
            statusTitle = "⚠️ 未授权辅助功能权限"
        } else if !controller.config.isEnabled {
            statusTitle = "已暂停（触发键：\(controller.config.triggerKey.shortSymbol)）"
        } else if controller.eventTapActive {
            statusTitle = "运行中（\(controller.config.triggerKey.shortSymbol) + 字母）"
        } else {
            statusTitle = "监听器未启动"
        }

        let statusMenuItem = NSMenuItem(title: statusTitle, action: nil, keyEquivalent: "")
        statusMenuItem.isEnabled = false
        menu.addItem(statusMenuItem)

        if !controller.accessibilityGranted {
            let grantItem = NSMenuItem(
                title: "前往授予辅助功能权限...",
                action: #selector(grantPermissionClicked),
                keyEquivalent: ""
            )
            grantItem.target = self
            menu.addItem(grantItem)
        }

        menu.addItem(.separator())

        let toggleTitle = controller.config.isEnabled ? "暂停快捷键监听" : "恢复快捷键监听"
        let toggleItem = NSMenuItem(title: toggleTitle, action: #selector(toggleEnabledClicked), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)

        let hudItem = NSMenuItem(title: "预览快捷键 HUD", action: #selector(previewHUDClicked), keyEquivalent: "")
        hudItem.target = self
        menu.addItem(hudItem)

        let settingsItem = NSMenuItem(title: "设置...", action: #selector(openSettingsClicked), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 RightCmd", action: #selector(quitClicked), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    @objc private func grantPermissionClicked() {
        controller.requestAccessibilityPermission()
    }

    @objc private func toggleEnabledClicked() {
        controller.config.isEnabled.toggle()
    }

    @objc private func previewHUDClicked() {
        controller.toggleHUDPreview()
    }

    @objc private func openSettingsClicked() {
        openSettingsWindow()
    }

    @objc private func quitClicked() {
        NSApp.terminate(nil)
    }

    private func openSettingsWindow() {
        if let existing = settingsWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let hosting = NSHostingController(rootView: SettingsView(controller: controller))
        let window = NSWindow(contentViewController: hosting)
        window.title = "RightCmd 设置"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow = window
    }
}
