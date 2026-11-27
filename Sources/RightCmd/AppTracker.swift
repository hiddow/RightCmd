import AppKit
import Foundation
import RightCmdCore

@MainActor
final class AppTracker {
    var onAppsChanged: (() -> Void)?
    var onAppActivated: ((RunningAppInfo) -> Void)?

    private(set) var runningApps: [RunningAppInfo] = []
    private var iconCache: [String: NSImage] = [:]
    private var observers: [NSObjectProtocol] = []

    func start() {
        refreshRunningApps()

        let center = NSWorkspace.shared.notificationCenter
        let refreshNames: [NSNotification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification,
            NSWorkspace.activeSpaceDidChangeNotification
        ]

        for name in refreshNames {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.refreshRunningApps()
                }
            }
            observers.append(token)
        }

        let activateToken = center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let activatedApp = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard let self else { return }
                self.refreshRunningApps()
                if let activatedApp, activatedApp.activationPolicy == .regular {
                    self.onAppActivated?(Self.makeAppInfo(from: activatedApp))
                }
            }
        }
        observers.append(activateToken)
    }

    func stop() {
        let center = NSWorkspace.shared.notificationCenter
        for token in observers {
            center.removeObserver(token)
        }
        observers.removeAll()
    }

    func refreshRunningApps() {
        let apps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && !$0.isTerminated }
            .map(Self.makeAppInfo(from:))
        self.runningApps = apps
        onAppsChanged?()
    }

    func icon(forPath path: String?, pid: Int32?) -> NSImage {
        if let path, !path.isEmpty {
            if let cached = iconCache[path] {
                return cached
            }
            if FileManager.default.fileExists(atPath: path) {
                let image = NSWorkspace.shared.icon(forFile: path)
                image.size = NSSize(width: 32, height: 32)
                iconCache[path] = image
                return image
            }
        }
        if let pid, let running = NSRunningApplication(processIdentifier: pid), let icon = running.icon {
            return icon
        }
        return NSImage(systemSymbolName: "app.fill", accessibilityDescription: nil) ?? NSImage()
    }

    static func makeAppInfo(from app: NSRunningApplication) -> RunningAppInfo {
        let bundleFileName = app.bundleURL?.deletingPathExtension().lastPathComponent
        let name = app.localizedName ?? bundleFileName ?? app.bundleIdentifier ?? "App"
        return RunningAppInfo(
            pid: app.processIdentifier,
            bundleIdentifier: app.bundleIdentifier,
            localizedName: name,
            bundleFileName: bundleFileName,
            bundlePath: app.bundleURL?.path,
            isActive: app.isActive,
            isHidden: app.isHidden
        )
    }
}
