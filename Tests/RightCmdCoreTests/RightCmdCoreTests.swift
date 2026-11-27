import Foundation
import Testing
@testable import RightCmdCore

@Suite("TriggerStateMachine")
struct TriggerStateMachineTests {
    @Test("Left Command never triggers Right Command shortcuts")
    func leftCommandIsIgnored() {
        var sm = TriggerStateMachine()
        let leftCmdFlags = ModifierMasks.groupCommand | ModifierMasks.leftCommand

        let flagsOutcome = sm.handleFlagsChanged(
            keyCode: 0x37,
            rawFlags: leftCmdFlags,
            triggerKey: .rightCommand
        )
        #expect(flagsOutcome == .none)
        #expect(!sm.isTriggerActive)

        let keyOutcome = sm.handleKeyDown(
            normalizedKey: "c",
            rawFlags: leftCmdFlags,
            triggerKey: .rightCommand,
            isAutoRepeat: false
        )
        #expect(keyOutcome == .passThrough(cancelHUD: false))
    }

    @Test("Right Command alone triggers shortcut and releases cleanly")
    func rightCommandTriggersAndReleases() {
        var sm = TriggerStateMachine()
        let rightCmdFlags = ModifierMasks.groupCommand | ModifierMasks.rightCommand

        #expect(
            sm.handleFlagsChanged(
                keyCode: TriggerKey.rightCommand.keyCode,
                rawFlags: rightCmdFlags,
                triggerKey: .rightCommand
            ) == .triggerPressed
        )
        #expect(sm.isTriggerActive)

        #expect(
            sm.handleKeyDown(
                normalizedKey: "S",
                rawFlags: rightCmdFlags,
                triggerKey: .rightCommand,
                isAutoRepeat: false
            ) == .triggerShortcut(key: "s")
        )

        // Auto-repeat should not re-trigger while key is held
        #expect(
            sm.handleKeyDown(
                normalizedKey: "s",
                rawFlags: rightCmdFlags,
                triggerKey: .rightCommand,
                isAutoRepeat: true
            ) == .passThrough(cancelHUD: false)
        )

        #expect(
            sm.handleFlagsChanged(
                keyCode: TriggerKey.rightCommand.keyCode,
                rawFlags: 0,
                triggerKey: .rightCommand
            ) == .triggerReleased
        )
        #expect(!sm.isTriggerActive)
    }

    @Test("Compound modifiers like Right Cmd + Shift pass through and cancel HUD")
    func compoundModifiersPassThrough() {
        var sm = TriggerStateMachine()
        let rightCmdFlags = ModifierMasks.groupCommand | ModifierMasks.rightCommand
        let rightCmdPlusShift = rightCmdFlags | ModifierMasks.groupShift | ModifierMasks.leftShift

        #expect(
            sm.handleFlagsChanged(
                keyCode: TriggerKey.rightCommand.keyCode,
                rawFlags: rightCmdFlags,
                triggerKey: .rightCommand
            ) == .triggerPressed
        )

        #expect(
            sm.handleFlagsChanged(
                keyCode: 0x38,
                rawFlags: rightCmdPlusShift,
                triggerKey: .rightCommand
            ) == .cancelledByOtherModifier
        )
        #expect(!sm.isTriggerActive)

        #expect(
            sm.handleKeyDown(
                normalizedKey: "4",
                rawFlags: rightCmdPlusShift,
                triggerKey: .rightCommand,
                isAutoRepeat: false
            ) == .passThrough(cancelHUD: false)
        )
    }

    @Test("External keyboard fallback works when device-dependent modifier bits are omitted")
    func externalKeyboardWithoutDeviceMaskFallback() {
        var sm = TriggerStateMachine()
        let groupOnlyFlags = ModifierMasks.groupCommand

        // Left Command keyCode without device mask must NOT activate
        #expect(
            sm.handleFlagsChanged(
                keyCode: 0x37,
                rawFlags: groupOnlyFlags,
                triggerKey: .rightCommand
            ) == .none
        )
        #expect(
            sm.handleKeyDown(
                normalizedKey: "c",
                rawFlags: groupOnlyFlags,
                triggerKey: .rightCommand,
                isAutoRepeat: false
            ) == .passThrough(cancelHUD: false)
        )

        // Release and press Right Command keyCode without device mask
        _ = sm.handleFlagsChanged(keyCode: 0x37, rawFlags: 0, triggerKey: .rightCommand)
        #expect(
            sm.handleFlagsChanged(
                keyCode: TriggerKey.rightCommand.keyCode,
                rawFlags: groupOnlyFlags,
                triggerKey: .rightCommand
            ) == .triggerPressed
        )
        #expect(
            sm.handleKeyDown(
                normalizedKey: "c",
                rawFlags: groupOnlyFlags,
                triggerKey: .rightCommand,
                isAutoRepeat: false
            ) == .triggerShortcut(key: "c")
        )
    }

    @Test("Alternative trigger keys distinguish right vs left sides")
    func alternativeTriggerKeys() {
        var sm = TriggerStateMachine()
        let rightOpt = ModifierMasks.groupOption | ModifierMasks.rightOption
        let leftOpt = ModifierMasks.groupOption | ModifierMasks.leftOption

        #expect(
            sm.handleFlagsChanged(keyCode: 0x3A, rawFlags: leftOpt, triggerKey: .rightOption) == .none
        )
        #expect(
            sm.handleFlagsChanged(keyCode: 0x3D, rawFlags: rightOpt, triggerKey: .rightOption) == .triggerPressed
        )
        #expect(
            sm.handleKeyDown(normalizedKey: "t", rawFlags: rightOpt, triggerKey: .rightOption, isAutoRepeat: false)
            == .triggerShortcut(key: "t")
        )
    }
}

@Suite("AppSwitcherEngine")
struct AppSwitcherEngineTests {
    private let chrome = RunningAppInfo(
        pid: 101,
        bundleIdentifier: "com.google.Chrome",
        localizedName: "Google Chrome",
        bundleFileName: "Google Chrome",
        isActive: true
    )
    private let cursor = RunningAppInfo(
        pid: 102,
        bundleIdentifier: "com.todesktop.cursor",
        localizedName: "Cursor",
        bundleFileName: "Cursor"
    )
    private let calendar = RunningAppInfo(
        pid: 103,
        bundleIdentifier: "com.apple.iCal",
        localizedName: "日历",
        bundleFileName: "Calendar"
    )
    private let code = RunningAppInfo(
        pid: 104,
        bundleIdentifier: "com.microsoft.VSCode",
        localizedName: "Code",
        bundleFileName: "Visual Studio Code"
    )
    private let finder = RunningAppInfo(
        pid: 105,
        bundleIdentifier: "com.apple.finder",
        localizedName: "访达",
        bundleFileName: "Finder"
    )

    @Test("Localized Chinese app names fall back to English bundle filename initials")
    func localizedChineseNameFallsBackToBundleFilename() {
        var engine = AppSwitcherEngine()
        let apps = [finder, calendar]
        let config = SwitcherConfig.default

        #expect(finder.primaryShortcutKey == "f")
        #expect(calendar.primaryShortcutKey == "c")

        #expect(engine.resolveAction(for: "f", runningApps: apps, config: config) == .activate(finder))
        #expect(engine.resolveAction(for: "c", runningApps: apps, config: config) == .activate(calendar))
    }

    @Test("Multiple same-initial apps cycle through all 3 candidates without bouncing between only 2")
    func sameInitialCyclesThroughThreeApps() {
        let activeCursor = RunningAppInfo(
            pid: cursor.pid,
            bundleIdentifier: cursor.bundleIdentifier,
            localizedName: cursor.localizedName,
            bundleFileName: cursor.bundleFileName,
            isActive: true
        )
        let apps = [activeCursor, calendar, code]
        var engine = AppSwitcherEngine(initialMRU: [activeCursor.identityKey, code.identityKey, calendar.identityKey])
        let config = SwitcherConfig.default

        // 1st press: switches away from active Cursor to MRU next (Code)
        #expect(engine.resolveAction(for: "c", runningApps: apps, config: config) == .activate(code))
        // 2nd press while trigger still held: moves on to Calendar
        #expect(engine.resolveAction(for: "c", runningApps: apps, config: config) == .activate(calendar))
        // 3rd press: wraps around to Cursor
        #expect(engine.resolveAction(for: "c", runningApps: apps, config: config) == .activate(activeCursor))

        // After releasing trigger and recording Calendar activation, next fresh press should jump to MRU non-active
        engine.endCycleSession()
        engine.recordActivation(identityKey: code.identityKey)
        let activeCode = RunningAppInfo(
            pid: code.pid,
            bundleIdentifier: code.bundleIdentifier,
            localizedName: code.localizedName,
            bundleFileName: code.bundleFileName,
            isActive: true
        )
        let updatedApps = [cursor, calendar, activeCode]
        #expect(engine.resolveAction(for: "c", runningApps: updatedApps, config: config) == .activate(cursor))
    }

    @Test("Static binding overrides dynamic initial and launches when app is not running")
    func staticBindingPriorityAndAutoLaunch() {
        let terminalBinding = StaticBinding(
            key: "c",
            bundleIdentifier: "com.apple.Terminal",
            appName: "Terminal",
            appPath: "/System/Applications/Utilities/Terminal.app"
        )
        var config = SwitcherConfig.default
        config.staticBindings["c"] = terminalBinding

        var engine = AppSwitcherEngine()
        let apps = [cursor]

        // Not running + launch enabled -> launch Terminal instead of activating Cursor
        #expect(engine.resolveAction(for: "c", runningApps: apps, config: config) == .launch(terminalBinding))

        // Launch disabled -> none
        config.launchUnrunningStaticApps = false
        #expect(engine.resolveAction(for: "c", runningApps: apps, config: config) == .none)
    }

    @Test("Repeat press on active app respects hide / switchToPrevious / doNothing")
    func repeatPressBehaviors() {
        let activeFinder = RunningAppInfo(
            pid: finder.pid,
            bundleIdentifier: finder.bundleIdentifier,
            localizedName: finder.localizedName,
            bundleFileName: finder.bundleFileName,
            isActive: true
        )
        let apps = [activeFinder, cursor]
        var engine = AppSwitcherEngine(initialMRU: [activeFinder.identityKey, cursor.identityKey])

        var config = SwitcherConfig.default
        config.repeatPressBehavior = .hideCurrentApp
        #expect(engine.resolveAction(for: "f", runningApps: apps, config: config) == .hide(activeFinder))

        config.repeatPressBehavior = .switchToPreviousApp
        #expect(engine.resolveAction(for: "f", runningApps: apps, config: config) == .activate(cursor))

        config.repeatPressBehavior = .doNothing
        #expect(engine.resolveAction(for: "f", runningApps: apps, config: config) == .none)
    }

    @Test("ConfigStore round-trips configuration to disk")
    func configStorePersistence() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("RightCmdTests-\(UUID().uuidString)")
            .appendingPathComponent("config.json")
        defer { try? FileManager.default.removeItem(at: tempURL.deletingLastPathComponent()) }

        let store = ConfigStore(fileURL: tempURL)
        var original = SwitcherConfig.default
        original.triggerKey = .rightOption
        original.repeatPressBehavior = .switchToPreviousApp
        original.hudDelayMs = 400
        original.staticBindings["t"] = StaticBinding(
            key: "t",
            bundleIdentifier: "com.apple.Terminal",
            appName: "Terminal",
            appPath: "/System/Applications/Utilities/Terminal.app"
        )

        try store.save(original)
        let loaded = store.load()
        #expect(loaded == original)
    }
}
