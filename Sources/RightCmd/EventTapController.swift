import ApplicationServices
import CoreGraphics
import Foundation
import RightCmdCore

@MainActor
final class EventTapController {
    var triggerKey: TriggerKey = .rightCommand {
        didSet {
            if oldValue != triggerKey {
                stateMachine.reset()
            }
        }
    }

    var isEnabled: Bool = true {
        didSet {
            if !isEnabled {
                stateMachine.reset()
                onTriggerReleased?()
            }
        }
    }

    var onTriggerPressed: (() -> Void)?
    var onTriggerReleased: (() -> Void)?
    var onCancelHUD: (() -> Void)?
    /// Returns `true` if the shortcut was handled and the key event should be swallowed.
    var onShortcutTriggered: ((String) -> Bool)?

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var stateMachine = TriggerStateMachine()

    var isRunning: Bool {
        eventTap != nil
    }

    @discardableResult
    func start() -> Bool {
        guard eventTap == nil else { return true }
        guard AXIsProcessTrusted() else { return false }

        let eventMask: CGEventMask =
            (1 << CGEventType.flagsChanged.rawValue) |
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.rightMouseDown.rawValue)

        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: { _, type, event, refcon in
                guard let refcon else {
                    return Unmanaged.passUnretained(event)
                }
                let controller = Unmanaged<EventTapController>.fromOpaque(refcon).takeUnretainedValue()
                let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
                let rawFlags = event.flags.rawValue
                let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0

                let shouldSwallow = MainActor.assumeIsolated {
                    controller.handleEvent(
                        type: type,
                        keyCode: keyCode,
                        rawFlags: rawFlags,
                        isAutoRepeat: isRepeat
                    )
                }
                return shouldSwallow ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: userInfo
        ) else {
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        self.eventTap = tap
        self.runLoopSource = source
        self.stateMachine.reset()
        return true
    }

    func stop() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
        stateMachine.reset()
    }

    /// Returns `true` if the event should be swallowed and not delivered to the active application.
    private func handleEvent(
        type: CGEventType,
        keyCode: UInt16,
        rawFlags: UInt64,
        isAutoRepeat: Bool
    ) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            stateMachine.reset()
            onTriggerReleased?()
            return false
        }

        guard isEnabled else {
            return false
        }

        switch type {
        case .leftMouseDown, .rightMouseDown:
            if stateMachine.isTriggerActive {
                onCancelHUD?()
            }
            return false

        case .flagsChanged:
            let outcome = stateMachine.handleFlagsChanged(
                keyCode: keyCode,
                rawFlags: rawFlags,
                triggerKey: triggerKey
            )
            switch outcome {
            case .triggerPressed:
                onTriggerPressed?()
            case .triggerReleased:
                onTriggerReleased?()
            case .cancelledByOtherModifier:
                onCancelHUD?()
                onTriggerReleased?()
            case .none:
                break
            }
            return false

        case .keyDown:
            let translated = KeyCodeTranslator.translateToShortcutKey(CGKeyCode(keyCode))

            let outcome = stateMachine.handleKeyDown(
                normalizedKey: translated,
                rawFlags: rawFlags,
                triggerKey: triggerKey,
                isAutoRepeat: isAutoRepeat
            )

            switch outcome {
            case .triggerShortcut(let key):
                // Swallow handled shortcuts so the frontmost app never sees Cmd+letter.
                return onShortcutTriggered?(key) ?? false
            case .passThrough(let cancelHUD):
                if cancelHUD {
                    onCancelHUD?()
                }
                return false
            }

        default:
            return false
        }
    }
}
