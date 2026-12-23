import Foundation

/// The escape sequences that reach past the screen: the window title and a desktop notification. Terminals that do not
/// know a sequence ignore it, so these are safe to send everywhere.
public enum TerminalIntegration {
    /// OSC 2: sets the window (and tab) title.
    public static func title(_ text: String) -> String {
        "\u{1B}]2;\(clean(text))\u{1B}\\"
    }

    /// A desktop notification in the form the terminal speaks, followed by BEL so terminals without notifications still
    /// mark the tab or bounce the dock. kitty takes OSC 99; urxvt, foot and the VTE terminals take OSC 777; iTerm2, WezTerm,
    /// Ghostty, Windows Terminal and the rest take OSC 9. `appID` names the sender in kitty's grouped notifications.
    public static func notification(title: String, body: String, appID: String = "tessera",
                                    environment: [String: String] = ProcessInfo.processInfo.environment) -> String {
        let title = clean(title), body = clean(body)
        // kitty allows only these characters in an identifier; others could add fields or end the sequence.
        let allowed = appID.unicodeScalars.filter { $0.isASCII && ($0.properties.isAlphabetic || ("0"..."9").contains($0) || "-_+.".unicodeScalars.contains($0)) }
        let appID = allowed.isEmpty ? "tessera" : String(String.UnicodeScalarView(allowed.prefix(200)))
        let program = (environment["TERM_PROGRAM"] ?? "").lowercased()
        let term = (environment["TERM"] ?? "").lowercased()
        let sequence: String
        if term.contains("kitty") || environment["KITTY_WINDOW_ID"] != nil {
            sequence = "\u{1B}]99;i=\(appID):d=0;\(title)\u{1B}\\\u{1B}]99;i=\(appID):d=1:p=body;\(body)\u{1B}\\"
        } else if term.hasPrefix("rxvt") || term.hasPrefix("foot") || environment["VTE_VERSION"] != nil {
            sequence = "\u{1B}]777;notify;\(title.replacingOccurrences(of: ";", with: ","));\(body)\u{1B}\\"
        } else {
            sequence = "\u{1B}]9;\(title): \(body)\u{1B}\\"
        }
        return sequence + "\u{07}"
    }

    /// Text with the control characters taken out, so it cannot end the sequence early, hidden characters shown as U+FFFD,
    /// and kept to a sane length.
    static func clean(_ text: String) -> String {
        let visible = String(String.UnicodeScalarView(text.unicodeScalars.lazy.filter { !TextSafety.isControl($0) }.prefix(2000)))
        var out = ""
        var count = 0
        // Whole characters, so the cut leaves no joiner or half a flag at the end.
        for character in TextSafety.line(visible) {
            count += character.unicodeScalars.count
            if count > 200 { break }
            out.append(character)
        }
        return out
    }
}
