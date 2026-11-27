import Foundation

/// Device-dependent modifier masks from <IOKit/hidsystem/IOLLEvent.h>
/// and device-independent group masks from CoreGraphics CGEventFlags.
public enum ModifierMasks {
    public static let leftControl: UInt64   = 0x0000_0001
    public static let leftShift: UInt64     = 0x0000_0002
    public static let rightShift: UInt64    = 0x0000_0004
    public static let leftCommand: UInt64   = 0x0000_0008
    public static let rightCommand: UInt64  = 0x0000_0010
    public static let leftOption: UInt64    = 0x0000_0020
    public static let rightOption: UInt64   = 0x0000_0040
    public static let rightControl: UInt64  = 0x0000_2000

    public static let groupShift: UInt64    = 0x0002_0000
    public static let groupControl: UInt64  = 0x0004_0000
    public static let groupOption: UInt64   = 0x0008_0000
    public static let groupCommand: UInt64  = 0x0010_0000

    public static let allStandardGroups: UInt64 = groupShift | groupControl | groupOption | groupCommand
}

public enum TriggerKey: String, CaseIterable, Codable, Sendable, Identifiable {
    case rightCommand
    case rightOption
    case rightControl
    case leftOption

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .rightCommand: return "Right Command (右 ⌘)"
        case .rightOption:  return "Right Option (右 ⌥)"
        case .rightControl: return "Right Control (右 ⌃)"
        case .leftOption:   return "Left Option (左 ⌥)"
        }
    }

    public var shortSymbol: String {
        switch self {
        case .rightCommand: return "R⌘"
        case .rightOption:  return "R⌥"
        case .rightControl: return "R⌃"
        case .leftOption:   return "L⌥"
        }
    }

    public var keyCode: UInt16 {
        switch self {
        case .rightCommand: return 0x36 // 54
        case .rightOption:  return 0x3D // 61
        case .rightControl: return 0x3E // 62
        case .leftOption:   return 0x3A // 58
        }
    }

    public var deviceMask: UInt64 {
        switch self {
        case .rightCommand: return ModifierMasks.rightCommand
        case .rightOption:  return ModifierMasks.rightOption
        case .rightControl: return ModifierMasks.rightControl
        case .leftOption:   return ModifierMasks.leftOption
        }
    }

    public var oppositeDeviceMask: UInt64 {
        switch self {
        case .rightCommand: return ModifierMasks.leftCommand
        case .rightOption:  return ModifierMasks.leftOption
        case .rightControl: return ModifierMasks.leftControl
        case .leftOption:   return ModifierMasks.rightOption
        }
    }

    public var groupFlagMask: UInt64 {
        switch self {
        case .rightCommand: return ModifierMasks.groupCommand
        case .rightOption:  return ModifierMasks.groupOption
        case .rightControl: return ModifierMasks.groupControl
        case .leftOption:   return ModifierMasks.groupOption
        }
    }

    public var otherGroupMask: UInt64 {
        ModifierMasks.allStandardGroups & ~groupFlagMask
    }
}

public enum RepeatPressBehavior: String, CaseIterable, Codable, Sendable, Identifiable {
    case hideCurrentApp
    case switchToPreviousApp
    case doNothing

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .hideCurrentApp:      return "隐藏当前应用"
        case .switchToPreviousApp: return "切回上一个应用"
        case .doNothing:           return "不做操作"
        }
    }
}

public struct StaticBinding: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var key: String
    public var bundleIdentifier: String
    public var appName: String
    public var appPath: String

    public var id: String { key }

    public init(key: String, bundleIdentifier: String, appName: String, appPath: String) {
        self.key = StaticBinding.normalizeKey(key) ?? key.lowercased()
        self.bundleIdentifier = bundleIdentifier
        self.appName = appName
        self.appPath = appPath
    }

    public static func normalizeKey(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard trimmed.count == 1, let scalar = trimmed.unicodeScalars.first else {
            return nil
        }
        let isLetter = (scalar.value >= 97 && scalar.value <= 122) // a-z
        let isDigit = (scalar.value >= 48 && scalar.value <= 57)   // 0-9
        return (isLetter || isDigit) ? trimmed : nil
    }
}

public struct SwitcherConfig: Codable, Equatable, Sendable {
    public var triggerKey: TriggerKey
    public var repeatPressBehavior: RepeatPressBehavior
    public var showHUD: Bool
    public var hudDelayMs: Int
    public var launchUnrunningStaticApps: Bool
    public var isEnabled: Bool
    public var staticBindings: [String: StaticBinding]

    public init(
        triggerKey: TriggerKey = .rightCommand,
        repeatPressBehavior: RepeatPressBehavior = .hideCurrentApp,
        showHUD: Bool = true,
        hudDelayMs: Int = 280,
        launchUnrunningStaticApps: Bool = true,
        isEnabled: Bool = true,
        staticBindings: [String: StaticBinding] = [:]
    ) {
        self.triggerKey = triggerKey
        self.repeatPressBehavior = repeatPressBehavior
        self.showHUD = showHUD
        self.hudDelayMs = min(max(hudDelayMs, 0), 2000)
        self.launchUnrunningStaticApps = launchUnrunningStaticApps
        self.isEnabled = isEnabled
        self.staticBindings = staticBindings
    }

    public static let `default` = SwitcherConfig()
}

/// Snapshot of a regular GUI application tracked by the switcher.
public struct RunningAppInfo: Equatable, Hashable, Sendable, Identifiable {
    public let pid: Int32
    public let bundleIdentifier: String?
    public let localizedName: String
    public let bundleFileName: String?
    public let bundlePath: String?
    public let isActive: Bool
    public let isHidden: Bool

    public var id: Int32 { pid }

    /// Stable key used for MRU tracking even if an app lacks a bundle identifier.
    public var identityKey: String {
        if let bundleIdentifier, !bundleIdentifier.isEmpty {
            return bundleIdentifier
        }
        return "pid:\(pid)"
    }

    /// Primary ASCII initial used for dynamic first-letter matching.
    /// Prefers the ASCII letter of `localizedName`, falling back to `.app` bundle file name
    /// so localized macOS apps like "访达" (Finder.app) or "微信" (WeChat.app) still match F / W.
    public var primaryShortcutKey: String? {
        if let ch = Self.firstASCIILetterOrDigit(in: localizedName) {
            return ch
        }
        if let bundleFileName, let ch = Self.firstASCIILetterOrDigit(in: bundleFileName) {
            return ch
        }
        return nil
    }

    /// All candidate ASCII initials (e.g., both localized name and English bundle name if different).
    public var candidateShortcutKeys: Set<String> {
        var result: Set<String> = []
        if let ch = Self.firstASCIILetterOrDigit(in: localizedName) {
            result.insert(ch)
        }
        if let bundleFileName, let ch = Self.firstASCIILetterOrDigit(in: bundleFileName) {
            result.insert(ch)
        }
        return result
    }

    public init(
        pid: Int32,
        bundleIdentifier: String?,
        localizedName: String,
        bundleFileName: String? = nil,
        bundlePath: String? = nil,
        isActive: Bool = false,
        isHidden: Bool = false
    ) {
        self.pid = pid
        self.bundleIdentifier = bundleIdentifier
        self.localizedName = localizedName
        self.bundleFileName = bundleFileName
        self.bundlePath = bundlePath
        self.isActive = isActive
        self.isHidden = isHidden
    }

    private static func firstASCIILetterOrDigit(in text: String) -> String? {
        for scalar in text.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars {
            let v = scalar.value
            if (v >= 65 && v <= 90) || (v >= 97 && v <= 122) || (v >= 48 && v <= 57) {
                return String(scalar).lowercased()
            }
            // Only inspect the leading token; if the string starts with a non-ASCII letter (e.g. Chinese),
            // let the caller fall back to bundleFileName instead of grabbing a random ASCII char in the middle.
            if CharacterSet.letters.contains(scalar) {
                return nil
            }
        }
        return nil
    }
}

public struct ShortcutDisplayEntry: Equatable, Hashable, Sendable, Identifiable {
    public let key: String
    public let appName: String
    public let bundleIdentifier: String?
    public let appPath: String?
    public let pid: Int32?
    public let isStatic: Bool
    public let isRunning: Bool
    public let isActive: Bool
    public let additionalCount: Int
    public let candidateNames: [String]

    public var id: String { key }

    public init(
        key: String,
        appName: String,
        bundleIdentifier: String?,
        appPath: String?,
        pid: Int32?,
        isStatic: Bool,
        isRunning: Bool,
        isActive: Bool,
        additionalCount: Int,
        candidateNames: [String] = []
    ) {
        self.key = key
        self.appName = appName
        self.bundleIdentifier = bundleIdentifier
        self.appPath = appPath
        self.pid = pid
        self.isStatic = isStatic
        self.isRunning = isRunning
        self.isActive = isActive
        self.additionalCount = additionalCount
        self.candidateNames = candidateNames
    }
}
