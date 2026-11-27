import AppKit
import ApplicationServices
import Foundation
import RightCmdCore

@MainActor
enum WindowActivator {
    static func execute(_ action: SwitchAction) {
        switch action {
        case .none:
            break
        case .activate(let appInfo):
            activateApp(appInfo)
        case .hide(let appInfo):
            if let running = NSRunningApplication(processIdentifier: appInfo.pid) {
                running.hide()
            }
        case .launch(let binding):
            launchApp(binding)
        }
    }

    private static func activateApp(_ appInfo: RunningAppInfo) {
        guard let running = NSRunningApplication(processIdentifier: appInfo.pid) else {
            if let path = appInfo.bundlePath {
                openApplication(at: URL(fileURLWithPath: path))
            }
            return
        }

        if running.isHidden {
            running.unhide()
        }

        let activated = running.activate(options: [.activateAllWindows])
        let restoredWindow = restoreWindowIfNeeded(pid: appInfo.pid)

        // If activation failed or the app has zero windows open (e.g. Finder/Safari with all windows closed),
        // ask NSWorkspace to reopen/focus the app cleanly.
        if (!activated || !restoredWindow), let url = running.bundleURL {
            openApplication(at: url)
        }
    }

    private static func launchApp(_ binding: StaticBinding) {
        let preferredURL = URL(fileURLWithPath: binding.appPath)
        if FileManager.default.fileExists(atPath: preferredURL.path) {
            openApplication(at: preferredURL)
            return
        }
        if let resolved = NSWorkspace.shared.urlForApplication(withBundleIdentifier: binding.bundleIdentifier) {
            openApplication(at: resolved)
        }
    }

    private static func openApplication(at url: URL) {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config, completionHandler: nil)
    }

    /// Uses Accessibility API to unminimize a minimized window and raise the main window.
    /// Returns `true` if the app appears to have at least one window (or AX is unavailable).
    private static func restoreWindowIfNeeded(pid: Int32) -> Bool {
        guard AXIsProcessTrusted() else { return true }

        let axApp = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(axApp, 0.25)

        var windowsRef: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &windowsRef)
        guard result == .success, let windows = windowsRef as? [AXUIElement] else {
            return true
        }

        guard !windows.isEmpty else {
            return false
        }

        var visibleWindows: [AXUIElement] = []
        var minimizedWindows: [AXUIElement] = []

        for window in windows {
            var minimizedRef: CFTypeRef?
            let minStatus = AXUIElementCopyAttributeValue(window, kAXMinimizedAttribute as CFString, &minimizedRef)
            let isMinimized = (minStatus == .success) && ((minimizedRef as? Bool) == true)
            if isMinimized {
                minimizedWindows.append(window)
            } else {
                visibleWindows.append(window)
            }
        }

        if let topVisible = visibleWindows.first {
            AXUIElementPerformAction(topVisible, kAXRaiseAction as CFString)
            return true
        }

        if let firstMinimized = minimizedWindows.first {
            AXUIElementSetAttributeValue(firstMinimized, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            AXUIElementPerformAction(firstMinimized, kAXRaiseAction as CFString)
            return true
        }

        return true
    }
}
