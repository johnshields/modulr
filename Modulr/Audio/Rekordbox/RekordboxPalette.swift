import SwiftUI

/**
 * RekordboxPalette
 * rekordbox's 62 hot cue colors as 0xRRGGBB, indexed by palette code 1-62
 * (code 0 is the default color). Values from Deep Symmetry's Beat Link,
 * CueList.findRekordboxColor.
 */
enum RekordboxPalette {
    static let hotCue: [UInt32] = [
        0x305AFF, 0x5073FF, 0x508CFF, 0x50A0FF, 0x50B4FF, 0x50B0F2, 0x50AEE8, 0x45ACDB,
        0x00E0FF, 0x19DAF0, 0x32D2E6, 0x21B4B9, 0x20AAA0, 0x1FA392, 0x19A08C, 0x14A584,
        0x14AA7D, 0x10B176, 0x30D26E, 0x37DE5A, 0x3CEB50, 0x28E214, 0x7DC13D, 0x8CC832,
        0x9BD723, 0xA5E116, 0xA5DC0A, 0xAAD208, 0xB4C805, 0xB4BE04, 0xBAB404, 0xC3AF04,
        0xE1AA00, 0xFFA000, 0xFF9600, 0xFF8C00, 0xFF7500, 0xE0641B, 0xE0461E, 0xE0301E,
        0xE02823, 0xE62828, 0xFF376F, 0xFF2D6F, 0xFF127B, 0xF51E8C, 0xEB2DA0, 0xE637B4,
        0xDE44CF, 0xDE448D, 0xE630B4, 0xE619DC, 0xE600FF, 0xDC00FF, 0xCC00FF, 0xB432FF,
        0xB93CFF, 0xC542FF, 0xAA5AFF, 0xAA72FF, 0x8272FF, 0x6473FF
    ]

    // The palette code rekordbox gives each pad, by cue kind.
    static let padCodes = [1: 43, 2: 8, 3: 23, 5: 60, 6: 19, 7: 38, 8: 1, 9: 32]

    // Red, green and blue (0-1) for a palette code, nil outside 1-62.
    static func rgb(_ code: Int?) -> (red: Double, green: Double, blue: Double)? {
        guard let code, (1...hotCue.count).contains(code) else { return nil }
        return split(hotCue[code - 1])
    }

    static func split(_ value: UInt32) -> (red: Double, green: Double, blue: Double) {
        (Double(value >> 16 & 0xFF) / 255, Double(value >> 8 & 0xFF) / 255, Double(value & 0xFF) / 255)
    }

    // A color from split or rgb, for drawing.
    static func color(_ rgb: (red: Double, green: Double, blue: Double)) -> Color {
        Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }
}
