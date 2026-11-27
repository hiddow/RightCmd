import Foundation

/// Pure state machine that distinguishes the configured trigger modifier (e.g. Right Command)
/// from its opposite-side counterpart (e.g. Left Command) and compound shortcuts.
public struct TriggerStateMachine: Sendable {
    public enum FlagsOutcome: Equatable, Sendable {
        case none
        case triggerPressed
        case triggerReleased
        case cancelledByOtherModifier
    }

    public enum KeyDownOutcome: Equatable, Sendable {
        case passThrough(cancelHUD: Bool)
        case triggerShortcut(key: String)
    }

    public private(set) var isTriggerActive: Bool = false
    private var sawTargetKeyDownWithoutDeviceMask: Bool = false

    public init() {}

    public mutating func reset() {
        isTriggerActive = false
        sawTargetKeyDownWithoutDeviceMask = false
    }

    /// Processes a `flagsChanged` event.
    /// - Parameters:
    ///   - keyCode: Virtual key code from the event.
    ///   - rawFlags: Raw 64-bit `CGEventFlags` bitmask.
    ///   - triggerKey: Configured trigger key.
    public mutating func handleFlagsChanged(
        keyCode: UInt16,
        rawFlags: UInt64,
        triggerKey: TriggerKey
    ) -> FlagsOutcome {
        let groupPressed = (rawFlags & triggerKey.groupFlagMask) != 0
        let otherGroupPressed = (rawFlags & triggerKey.otherGroupMask) != 0
        let targetDevicePressed = (rawFlags & triggerKey.deviceMask) != 0
        let oppositeDevicePressed = (rawFlags & triggerKey.oppositeDeviceMask) != 0
        let hasDeviceBits = targetDevicePressed || oppositeDevicePressed

        // Track keyCode fallback for third-party keyboards that omit device-dependent modifier bits.
        if !groupPressed {
            sawTargetKeyDownWithoutDeviceMask = false
        } else if !hasDeviceBits && keyCode == triggerKey.keyCode {
            sawTargetKeyDownWithoutDeviceMask = true
        }

        let isExclusiveTargetHeld: Bool = {
            guard groupPressed, !otherGroupPressed, !oppositeDevicePressed else {
                return false
            }
            if targetDevicePressed {
                return true
            }
            return !hasDeviceBits && sawTargetKeyDownWithoutDeviceMask
        }()

        if isExclusiveTargetHeld {
            if !isTriggerActive {
                isTriggerActive = true
                return .triggerPressed
            }
            return .none
        }

        if isTriggerActive {
            isTriggerActive = false
            if otherGroupPressed || oppositeDevicePressed {
                return .cancelledByOtherModifier
            }
            return .triggerReleased
        }

        return .none
    }

    /// Processes a `keyDown` event.
    /// - Parameters:
    ///   - normalizedKey: Lowercase ASCII letter/digit (a-z, 0-9) if applicable, otherwise `nil`.
    ///   - rawFlags: Raw 64-bit `CGEventFlags` bitmask on the keyDown event.
    ///   - triggerKey: Configured trigger key.
    ///   - isAutoRepeat: Whether the keyDown is a keyboard auto-repeat event.
    public mutating func handleKeyDown(
        normalizedKey: String?,
        rawFlags: UInt64,
        triggerKey: TriggerKey,
        isAutoRepeat: Bool
    ) -> KeyDownOutcome {
        let groupPressed = (rawFlags & triggerKey.groupFlagMask) != 0
        let otherGroupPressed = (rawFlags & triggerKey.otherGroupMask) != 0
        let targetDevicePressed = (rawFlags & triggerKey.deviceMask) != 0
        let oppositeDevicePressed = (rawFlags & triggerKey.oppositeDeviceMask) != 0
        let hasDeviceBits = targetDevicePressed || oppositeDevicePressed

        let isValidTrigger: Bool = {
            guard groupPressed, !otherGroupPressed, !oppositeDevicePressed else {
                return false
            }
            if targetDevicePressed {
                return true
            }
            return !hasDeviceBits && isTriggerActive
        }()

        guard isValidTrigger else {
            let shouldCancel = isTriggerActive
            if !groupPressed || otherGroupPressed || oppositeDevicePressed {
                isTriggerActive = false
                sawTargetKeyDownWithoutDeviceMask = false
            }
            return .passThrough(cancelHUD: shouldCancel)
        }

        isTriggerActive = true

        guard let normalizedKey, let cleanKey = StaticBinding.normalizeKey(normalizedKey) else {
            return .passThrough(cancelHUD: true)
        }

        // Ignore auto-repeat while holding down a letter so we don't rapidly strobe apps.
        if isAutoRepeat {
            return .passThrough(cancelHUD: false)
        }

        return .triggerShortcut(key: cleanKey)
    }
}
