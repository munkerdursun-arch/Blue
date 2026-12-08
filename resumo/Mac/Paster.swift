import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// Colle un texte dans l'appli au premier plan (simule ⌘V).
/// Nécessite l'autorisation « Accessibilité » ; sans elle, le texte est seulement copié.
enum Paster {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Ouvre la demande d'autorisation Accessibilité de macOS.
    static func requestAccess() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    /// - Returns: true si le texte a été collé, false s'il a seulement été copié.
    @discardableResult
    static func paste(_ text: String) -> Bool {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        guard isTrusted else { return false }

        let source = CGEventSource(stateID: .combinedSessionState)
        let key = CGKeyCode(kVK_ANSI_V)
        let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
        return true
    }
}
