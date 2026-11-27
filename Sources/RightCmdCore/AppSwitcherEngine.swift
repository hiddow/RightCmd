import Foundation

public enum SwitchAction: Equatable, Sendable {
    case activate(RunningAppInfo)
    case hide(RunningAppInfo)
    case launch(StaticBinding)
    case none
}

/// Core pure-logic decision engine for mapping shortcut keys to apps,
/// maintaining MRU order, cycling same-initial apps, and handling repeat presses.
public struct AppSwitcherEngine: Sendable {
    private struct CycleSession: Equatable, Sendable {
        let key: String
        let orderedPIDs: [Int32]
        var currentIndex: Int
    }

    public private(set) var mruOrder: [String] = []
    private var cycleSession: CycleSession?

    public init(initialMRU: [String] = []) {
        self.mruOrder = initialMRU
    }

    /// Records that an application became active (frontmost), moving it to the head of MRU.
    public mutating func recordActivation(identityKey: String) {
        mruOrder.removeAll { $0 == identityKey }
        mruOrder.insert(identityKey, at: 0)
    }

    /// Removes terminated applications from MRU history to keep memory bounded.
    public mutating func pruneMRU(keeping runningApps: [RunningAppInfo]) {
        let valid = Set(runningApps.map(\.identityKey))
        mruOrder.removeAll { !valid.contains($0) }
    }

    /// Ends any active same-letter cycle session (call when the trigger modifier is released).
    public mutating func endCycleSession() {
        cycleSession = nil
    }

    /// Resolves what action to perform for a pressed shortcut letter/digit.
    public mutating func resolveAction(
        for rawKey: String,
        runningApps: [RunningAppInfo],
        config: SwitcherConfig,
        ownBundleIdentifier: String? = nil
    ) -> SwitchAction {
        guard config.isEnabled, let key = StaticBinding.normalizeKey(rawKey) else {
            return .none
        }

        let eligibleApps = runningApps.filter { app in
            if let ownBundleIdentifier, app.bundleIdentifier == ownBundleIdentifier {
                return false
            }
            return true
        }

        let activeApp = eligibleApps.first(where: { $0.isActive && !$0.isHidden })

        // 1. Static binding takes top priority.
        if let binding = config.staticBindings[key] {
            cycleSession = nil
            if let matched = eligibleApps.first(where: { $0.bundleIdentifier == binding.bundleIdentifier }) {
                if matched.isActive && !matched.isHidden {
                    return resolveRepeatPress(activeApp: matched, eligibleApps: eligibleApps, behavior: config.repeatPressBehavior)
                }
                return .activate(matched)
            }
            if config.launchUnrunningStaticApps {
                return .launch(binding)
            }
            return .none
        }

        // 2. Dynamic first-letter matching across running apps.
        let candidates = dynamicCandidates(for: key, in: eligibleApps)
        guard !candidates.isEmpty else {
            cycleSession = nil
            return .none
        }

        if candidates.count == 1 {
            cycleSession = nil
            let target = candidates[0]
            if target.isActive && !target.isHidden {
                return resolveRepeatPress(activeApp: target, eligibleApps: eligibleApps, behavior: config.repeatPressBehavior)
            }
            return .activate(target)
        }

        // Multiple candidates share the same initial: cycle smoothly across all of them.
        if var session = cycleSession, session.key == key {
            let livePIDs = session.orderedPIDs.filter { pid in
                candidates.contains(where: { $0.pid == pid })
            }
            if !livePIDs.isEmpty {
                let nextIndex = (session.currentIndex + 1) % livePIDs.count
                let targetPID = livePIDs[nextIndex]
                session = CycleSession(key: key, orderedPIDs: livePIDs, currentIndex: nextIndex)
                cycleSession = session
                if let target = candidates.first(where: { $0.pid == targetPID }) {
                    return .activate(target)
                }
            }
        }

        // Start a fresh cycle session ordered by MRU, pushing the currently active app to the end
        // so the very first press switches away from it immediately.
        let ordered = orderCandidatesForFreshCycle(candidates, activePID: activeApp?.pid)
        cycleSession = CycleSession(
            key: key,
            orderedPIDs: ordered.map(\.pid),
            currentIndex: 0
        )
        return .activate(ordered[0])
    }

    /// Builds a sorted display map of every active shortcut (static + dynamic) for the HUD and Settings preview.
    public func buildShortcutMap(
        runningApps: [RunningAppInfo],
        config: SwitcherConfig,
        ownBundleIdentifier: String? = nil
    ) -> [ShortcutDisplayEntry] {
        let eligibleApps = runningApps.filter { app in
            if let ownBundleIdentifier, app.bundleIdentifier == ownBundleIdentifier {
                return false
            }
            return true
        }

        var entries: [String: ShortcutDisplayEntry] = [:]

        // First populate dynamic entries from running apps.
        var groupedDynamic: [String: [RunningAppInfo]] = [:]
        for app in eligibleApps {
            guard let key = app.primaryShortcutKey else { continue }
            groupedDynamic[key, default: []].append(app)
        }

        let activePID = eligibleApps.first(where: { $0.isActive && !$0.isHidden })?.pid

        for (key, apps) in groupedDynamic {
            let ordered = orderCandidatesForFreshCycle(apps, activePID: activePID)
            guard let primary = ordered.first else { continue }
            entries[key] = ShortcutDisplayEntry(
                key: key,
                appName: primary.localizedName,
                bundleIdentifier: primary.bundleIdentifier,
                appPath: primary.bundlePath,
                pid: primary.pid,
                isStatic: false,
                isRunning: true,
                isActive: primary.isActive && !primary.isHidden,
                additionalCount: max(0, apps.count - 1),
                candidateNames: ordered.map(\.localizedName)
            )
        }

        // Overlay static bindings (higher priority).
        for (rawKey, binding) in config.staticBindings {
            guard let key = StaticBinding.normalizeKey(rawKey) else { continue }
            let running = eligibleApps.first(where: { $0.bundleIdentifier == binding.bundleIdentifier })
            let displayName = running?.localizedName ?? binding.appName
            entries[key] = ShortcutDisplayEntry(
                key: key,
                appName: displayName,
                bundleIdentifier: binding.bundleIdentifier,
                appPath: running?.bundlePath ?? binding.appPath,
                pid: running?.pid,
                isStatic: true,
                isRunning: running != nil,
                isActive: (running?.isActive ?? false) && !(running?.isHidden ?? true),
                additionalCount: 0,
                candidateNames: [displayName]
            )
        }

        return entries.values.sorted { $0.key < $1.key }
    }

    private func resolveRepeatPress(
        activeApp: RunningAppInfo,
        eligibleApps: [RunningAppInfo],
        behavior: RepeatPressBehavior
    ) -> SwitchAction {
        switch behavior {
        case .hideCurrentApp:
            return .hide(activeApp)
        case .switchToPreviousApp:
            if let prev = findPreviousApp(excluding: activeApp, in: eligibleApps) {
                return .activate(prev)
            }
            return .none
        case .doNothing:
            return .none
        }
    }

    private func findPreviousApp(
        excluding current: RunningAppInfo,
        in eligibleApps: [RunningAppInfo]
    ) -> RunningAppInfo? {
        for identity in mruOrder where identity != current.identityKey {
            if let match = eligibleApps.first(where: { $0.identityKey == identity }) {
                return match
            }
        }
        return eligibleApps.first(where: { $0.pid != current.pid && !$0.isHidden })
            ?? eligibleApps.first(where: { $0.pid != current.pid })
    }

    private func dynamicCandidates(
        for key: String,
        in eligibleApps: [RunningAppInfo]
    ) -> [RunningAppInfo] {
        // First match by primary initial; if none match, allow secondary initial (e.g. bundle filename).
        let primaryMatches = eligibleApps.filter { $0.primaryShortcutKey == key }
        if !primaryMatches.isEmpty {
            return primaryMatches
        }
        return eligibleApps.filter { $0.candidateShortcutKeys.contains(key) }
    }

    private func orderCandidatesForFreshCycle(
        _ candidates: [RunningAppInfo],
        activePID: Int32?
    ) -> [RunningAppInfo] {
        let mruRanks: [String: Int] = Dictionary(
            uniqueKeysWithValues: mruOrder.enumerated().map { ($1, $0) }
        )

        return candidates.sorted { lhs, rhs in
            let lhsIsActive = (lhs.pid == activePID)
            let rhsIsActive = (rhs.pid == activePID)
            if lhsIsActive != rhsIsActive {
                return !lhsIsActive
            }

            let lhsRank = mruRanks[lhs.identityKey] ?? Int.max
            let rhsRank = mruRanks[rhs.identityKey] ?? Int.max
            if lhsRank != rhsRank {
                return lhsRank < rhsRank
            }

            let nameCmp = lhs.localizedName.localizedCaseInsensitiveCompare(rhs.localizedName)
            if nameCmp != .orderedSame {
                return nameCmp == .orderedAscending
            }
            return lhs.pid < rhs.pid
        }
    }
}
