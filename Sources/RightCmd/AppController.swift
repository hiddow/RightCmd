import AppKit
import ApplicationServices
import Foundation
import RightCmdCore
import ServiceManagement

@MainActor
final class AppController: ObservableObject {
    @Published var config: SwitcherConfig {
        didSet {
            guard !isLoadingConfig else { return }
            persistConfig()
            syncEventTapConfig()
            rebuildShortcutEntries()
        }
    }

    @Published private(set) var accessibilityGranted: Bool = false
    @Published private(set) var eventTapActive: Bool = false
    @Published private(set) var shortcutEntries: [ShortcutDisplayEntry] = []
    @Published private(set) var runningApps: [RunningAppInfo] = []
    @Published private(set) var highlightedKey: String?
    @Published private(set) var launchAtLogin: Bool = false
    @Published var launchAtLoginError: String?
    @Published var draftBindingKey: String = "t"
    @Published var draftRunningPID: Int32 = -1

    let configStore: ConfigStore
    let appTracker = AppTracker()
    private let eventTapController = EventTapController()
    private var engine = AppSwitcherEngine()
    private lazy var hudController = HUDPanelController(controller: self)

    private var isLoadingConfig = false
    private var permissionTimer: Timer?
    private var hudWorkItem: DispatchWorkItem?
    private var isHUDPreviewMode = false
    private var hasPromptedAccessibility = false

    private var ownBundleIdentifier: String? {
        Bundle.main.bundleIdentifier
    }

    init(configStore: ConfigStore = ConfigStore()) {
        self.configStore = configStore
        self.isLoadingConfig = true
        self.config = configStore.load()
        self.isLoadingConfig = false

        setupCallbacks()
        refreshLaunchAtLoginState()
    }

    func start() {
        appTracker.start()
        if let frontmost = NSWorkspace.shared.frontmostApplication,
           frontmost.activationPolicy == .regular {
            engine.recordActivation(identityKey: AppTracker.makeAppInfo(from: frontmost).identityKey)
        }
        rebuildShortcutEntries()
        syncEventTapConfig()
        checkPermissionAndStartTap()
    }

    func shutdown() {
        permissionTimer?.invalidate()
        permissionTimer = nil
        cancelScheduledHUD()
        hudController.hide()
        eventTapController.stop()
        appTracker.stop()
    }

    // MARK: - Accessibility & Event Tap

    func checkPermissionAndStartTap() {
        let trusted = AXIsProcessTrusted()
        accessibilityGranted = trusted

        if trusted {
            hasPromptedAccessibility = false
            if !eventTapController.isRunning {
                eventTapActive = eventTapController.start()
            } else {
                eventTapActive = true
            }
            permissionTimer?.invalidate()
            permissionTimer = nil
        } else {
            eventTapController.stop()
            eventTapActive = false
            startPermissionPolling()
        }
    }

    func requestAccessibilityPermission() {
        if !hasPromptedAccessibility {
            hasPromptedAccessibility = true
            // System prompt registers the app in Privacy & Security and provides its own
            // "Open System Settings" button, so don't also open System Settings immediately.
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        } else if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            // Fallback if the user dismissed the system prompt and clicks the button again.
            NSWorkspace.shared.open(url)
        }
        startPermissionPolling()
    }

    private func startPermissionPolling() {
        guard permissionTimer == nil else { return }
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.checkPermissionAndStartTap()
            }
        }
    }

    // MARK: - Static Bindings

    func setStaticBinding(key rawKey: String, appInfo: RunningAppInfo) {
        guard let key = StaticBinding.normalizeKey(rawKey),
              let bundleID = appInfo.bundleIdentifier, !bundleID.isEmpty else {
            return
        }
        let binding = StaticBinding(
            key: key,
            bundleIdentifier: bundleID,
            appName: appInfo.localizedName,
            appPath: appInfo.bundlePath ?? ""
        )
        config.staticBindings[key] = binding
    }

    func setStaticBinding(key rawKey: String, appURL: URL) {
        guard let key = StaticBinding.normalizeKey(rawKey),
              let bundle = Bundle(url: appURL),
              let bundleID = bundle.bundleIdentifier, !bundleID.isEmpty else {
            return
        }
        let displayName = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? appURL.deletingPathExtension().lastPathComponent
        let binding = StaticBinding(
            key: key,
            bundleIdentifier: bundleID,
            appName: displayName,
            appPath: appURL.path
        )
        config.staticBindings[key] = binding
    }

    func removeStaticBinding(forKey key: String) {
        config.staticBindings.removeValue(forKey: key)
    }

    // MARK: - Launch at Login

    func refreshLaunchAtLoginState() {
        launchAtLogin = (SMAppService.mainApp.status == .enabled)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        launchAtLoginError = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            launchAtLoginError = "设置开机自启失败（需从打包后的 .app 运行）：\(error.localizedDescription)"
        }
        refreshLaunchAtLoginState()
    }

    // MARK: - HUD Preview

    func toggleHUDPreview() {
        if isHUDPreviewMode {
            isHUDPreviewMode = false
            hudController.hide()
        } else {
            isHUDPreviewMode = true
            rebuildShortcutEntries()
            hudController.show()
        }
    }

    func revealConfigInFinder() {
        if !FileManager.default.fileExists(atPath: configStore.fileURL.path) {
            persistConfig()
        }
        NSWorkspace.shared.activateFileViewerSelecting([configStore.fileURL])
    }

    func icon(for entry: ShortcutDisplayEntry) -> NSImage {
        appTracker.icon(forPath: entry.appPath, pid: entry.pid)
    }

    func icon(for app: RunningAppInfo) -> NSImage {
        appTracker.icon(forPath: app.bundlePath, pid: app.pid)
    }

    func icon(for binding: StaticBinding) -> NSImage {
        appTracker.icon(forPath: binding.appPath, pid: nil)
    }

    // MARK: - Internal Wiring

    private func setupCallbacks() {
        appTracker.onAppsChanged = { [weak self] in
            guard let self else { return }
            self.runningApps = self.appTracker.runningApps
            self.engine.pruneMRU(keeping: self.runningApps)
            self.rebuildShortcutEntries()
        }

        appTracker.onAppActivated = { [weak self] app in
            guard let self else { return }
            if let own = self.ownBundleIdentifier, app.bundleIdentifier == own {
                return
            }
            self.engine.recordActivation(identityKey: app.identityKey)
            self.rebuildShortcutEntries()
        }

        eventTapController.onTriggerPressed = { [weak self] in
            self?.handleTriggerPressed()
        }

        eventTapController.onTriggerReleased = { [weak self] in
            self?.handleTriggerReleased()
        }

        eventTapController.onCancelHUD = { [weak self] in
            self?.cancelScheduledHUD()
            if self?.isHUDPreviewMode == false {
                self?.hudController.hide()
            }
        }

        eventTapController.onShortcutTriggered = { [weak self] key in
            guard let self else { return false }
            return self.handleShortcutTriggered(key: key)
        }
    }

    private func handleTriggerPressed() {
        guard config.isEnabled, config.showHUD else { return }
        cancelScheduledHUD()
        isHUDPreviewMode = false

        let delaySeconds = Double(config.hudDelayMs) / 1000.0
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.appTracker.refreshRunningApps()
            self.rebuildShortcutEntries()
            self.hudController.show()
        }
        hudWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delaySeconds, execute: work)
    }

    private func handleTriggerReleased() {
        cancelScheduledHUD()
        engine.endCycleSession()
        highlightedKey = nil
        if !isHUDPreviewMode {
            hudController.hide()
        }
    }

    private func handleShortcutTriggered(key: String) -> Bool {
        // Cancel pending HUD so rapid blind switching never flashes the overlay.
        cancelScheduledHUD()

        appTracker.refreshRunningApps()
        let action = engine.resolveAction(
            for: key,
            runningApps: appTracker.runningApps,
            config: config,
            ownBundleIdentifier: ownBundleIdentifier
        )

        WindowActivator.execute(action)

        if hudController.isVisible {
            highlightedKey = key
            rebuildShortcutEntries()
        }

        // Always swallow the trigger + letter/digit chord while the trigger key is held so an unbound
        // letter (e.g. R⌘+W or R⌘+Q when that app is closed) never accidentally closes or quits the frontmost app.
        return true
    }

    private func cancelScheduledHUD() {
        hudWorkItem?.cancel()
        hudWorkItem = nil
    }

    private func persistConfig() {
        try? configStore.save(config)
    }

    private func syncEventTapConfig() {
        eventTapController.triggerKey = config.triggerKey
        eventTapController.isEnabled = config.isEnabled
    }

    private func rebuildShortcutEntries() {
        shortcutEntries = engine.buildShortcutMap(
            runningApps: appTracker.runningApps,
            config: config,
            ownBundleIdentifier: ownBundleIdentifier
        )
        hudController.refreshLayoutIfVisible()
    }
}
