import Carbon
import CoreGraphics
import Foundation
import RightCmdCore

/// Translates hardware `CGKeyCode` values to lowercase ASCII letters/digits
/// using the current ASCII-capable keyboard layout so shortcuts work reliably
/// regardless of whether Chinese/IME input methods are active.
@MainActor
enum KeyCodeTranslator {
    static func translateToShortcutKey(_ keyCode: CGKeyCode) -> String? {
        if let translated = translateViaTIS(keyCode),
           let normalized = StaticBinding.normalizeKey(translated) {
            return normalized
        }
        return ansiFallbackMap[keyCode]
    }

    private static func translateViaTIS(_ keyCode: CGKeyCode) -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardInputSource()?.takeRetainedValue(),
              let rawLayoutData = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            return nil
        }

        let layoutData = unsafeBitCast(rawLayoutData, to: CFData.self)
        guard let bytePtr = CFDataGetBytePtr(layoutData) else {
            return nil
        }

        let layoutPtr = UnsafeRawPointer(bytePtr).assumingMemoryBound(to: UCKeyboardLayout.self)
        var deadKeyState: UInt32 = 0
        var chars = [UniChar](repeating: 0, count: 4)
        var actualLength: Int = 0

        let status = UCKeyTranslate(
            layoutPtr,
            keyCode,
            UInt16(kUCKeyActionDown),
            0, // No modifiers so we get the base ASCII symbol
            UInt32(LMGetKbdType()),
            OptionBits(kUCKeyTranslateNoDeadKeysBit),
            &deadKeyState,
            chars.count,
            &actualLength,
            &chars
        )

        guard status == noErr, actualLength > 0 else {
            return nil
        }
        return String(utf16CodeUnits: chars, count: actualLength)
    }

    private static let ansiFallbackMap: [CGKeyCode: String] = [
        0x00: "a", 0x0B: "b", 0x08: "c", 0x02: "d", 0x0E: "e",
        0x03: "f", 0x05: "g", 0x04: "h", 0x22: "i", 0x26: "j",
        0x28: "k", 0x25: "l", 0x2E: "m", 0x2D: "n", 0x1F: "o",
        0x23: "p", 0x0C: "q", 0x0F: "r", 0x01: "s", 0x11: "t",
        0x20: "u", 0x09: "v", 0x0D: "w", 0x07: "x", 0x10: "y",
        0x06: "z",
        0x1D: "0", 0x12: "1", 0x13: "2", 0x14: "3", 0x15: "4",
        0x17: "5", 0x16: "6", 0x1A: "7", 0x1C: "8", 0x19: "9"
    ]
}
