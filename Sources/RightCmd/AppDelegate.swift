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
        let accessibilityLabel: String
        if !controller.accessibilityGranted {
            symbolName = "exclamationmark.triangle"
            accessibilityLabel = "RightCmd，需要辅助功能权限"
        } else if !controller.config.isEnabled {
            symbolName = "command.square"
            accessibilityLabel = "RightCmd，已暂停"
        } else {
            symbolName = "command.square.fill"
            accessibilityLabel = "RightCmd，运行中"
        }
        let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: accessibilityLabel)?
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
            statusTitle = "需要辅助功能权限"
        } else if !controller.config.isEnabled {
            statusTitle = "已暂停 · 触发键 \(controller.config.triggerKey.shortSymbol)"
        } else if controller.eventTapActive {
            statusTitle = "运行中 · \(controller.config.triggerKey.shortSymbol) + 字母"
        } else {
            statusTitle = "监听器未启动"
        }

        menu.addItem(.sectionHeader(title: statusTitle))

        if !controller.accessibilityGranted {
            let grantItem = makeMenuItem(
                title: "前往授予辅助功能权限…",
                symbolName: "exclamationmark.shield",
                action: #selector(grantPermissionClicked)
            )
            menu.addItem(grantItem)
        }

        menu.addItem(.separator())

        let toggleItem = makeMenuItem(
            title: controller.config.isEnabled ? "暂停快捷键监听" : "恢复快捷键监听",
            symbolName: controller.config.isEnabled ? "pause.circle" : "play.circle",
            action: #selector(toggleEnabledClicked)
        )
        menu.addItem(toggleItem)

        let hudItem = makeMenuItem(
            title: "预览快捷键 HUD",
            symbolName: "square.grid.2x2",
            action: #selector(previewHUDClicked)
        )
        if !controller.shortcutEntries.isEmpty {
            hudItem.badge = NSMenuItemBadge(count: controller.shortcutEntries.count)
        }
        menu.addItem(hudItem)

        let settingsItem = makeMenuItem(
            title: "设置…",
            symbolName: "gearshape",
            action: #selector(openSettingsClicked),
            keyEquivalent: ","
        )
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = makeMenuItem(
            title: "退出 RightCmd",
            symbolName: nil,
            action: #selector(quitClicked),
            keyEquivalent: "q"
        )
        menu.addItem(quitItem)
    }

    private func makeMenuItem(
        title: String,
        symbolName: String?,
        action: Selector,
        keyEquivalent: String = ""
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = self
        if let symbolName {
            let config = NSImage.SymbolConfiguration(pointSize: 13.5, weight: .regular)
            let icon = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
                .withSymbolConfiguration(config)
            icon?.isTemplate = true
            item.image = icon
        }
        return item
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

        let tabController = SettingsTabViewController(controller: controller)
        let window = NSWindow(contentViewController: tabController)
        window.title = SettingsTabKind.general.title
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 540, height: 480)
        window.maxSize = NSSize(width: 720, height: 820)
        window.setContentSize(NSSize(width: 580, height: 580))
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow = window
    }
}
