import AppKit
import DeckDesign
import SwiftUI

/// LaraDeck-only colors on top of DeckKit's `DeckTheme`: the dump viewer palette
/// (one for all dark themes, one for all light themes) and the SwiftTerm colors.
extension DeckTheme {
    var dumpText: Color { Color(hex: isDark ? "#a795db" : "#8e81b1") }
    var dumpNumber: Color { Color(hex: isDark ? "#2bd4bd" : "#0d9488") }
    var dumpString: Color { Color(hex: isDark ? "#4ade80" : "#16a34a") }
    var dumpNote: Color { Color(hex: isDark ? "#828df8" : "#4f46e5") }
    var dumpReference: Color { Color(hex: "#9ca3b0") }
    var dumpProperty: Color { Color(hex: isDark ? "#e5e7eb" : "#4b5563") }
    var dumpMeta: Color { Color(hex: isDark ? "#bf83fc" : "#a855f7") }
    var dumpKey: Color { Color(hex: isDark ? "#4ade80" : "#16a34a") }
    var dumpIndex: Color { Color(hex: isDark ? "#61a6fa" : "#3b82f6") }
    var dumpEllipsis: Color { Color(hex: isDark ? "#fb923c" : "#ea580c") }

    /// Opaque terminal colors (SwiftTerm needs solid NSColors): the theme's console colors.
    var terminalBackground: NSColor { NSColor(consoleBackground) }
    var terminalForeground: NSColor { NSColor(consoleForeground) }
}
