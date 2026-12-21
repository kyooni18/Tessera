import TesseraTerminal

extension ScreenKey {
    /// The readline and editor keys of a terminal key event: word motions, line start and end, kill, undo and redo, and a
    /// line break. Plain characters, arrows and Enter are not editing keys and give `nil`, so a host can map them its own way.
    public static func editing(_ key: KeyEvent) -> ScreenKey? {
        let mods = key.modifiers
        switch key.code {
        case .enter where mods.contains(.shift) || mods.contains(.alt):
            return .newline
        case .backspace where mods.contains(.alt) || mods.contains(.ctrl):
            return .deleteWordBackward
        case .delete:
            return mods.contains(.alt) || mods.contains(.ctrl) ? .deleteWordForward : .deleteForward
        case .left where mods.contains(.alt) || mods.contains(.ctrl):
            return .wordLeft
        case .right where mods.contains(.alt) || mods.contains(.ctrl):
            return .wordRight
        case .char(let character):
            let lower = Character(character.lowercased())
            if mods == .ctrl || mods == [.ctrl, .shift] {
                switch lower {
                case "j": return .newline
                case "a": return .lineStart
                case "e": return .lineEnd
                case "k": return .killToEnd
                case "r": return .historySearch
                case "_", "/", "-", "7": return .undo
                case "z" where mods.contains(.shift): return .redo
                default: return nil
                }
            }
            if mods.contains(.alt), !mods.contains(.ctrl) {
                switch lower {
                case "b": return .wordLeft
                case "f": return .wordRight
                case "d": return .deleteWordForward
                case "z": return mods.contains(.shift) || character == "Z" ? .redo : .undo
                default: return nil
                }
            }
            return nil
        default:
            return nil
        }
    }
}
