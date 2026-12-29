import Foundation
import TesseraTerminal

/// The colours the screens' style roles are drawn in. A theme is a handful of base colours (background, text, accent, the
/// status and syntax colours); the surfaces, borders and quieter text are mixed from them, so every built-in theme and every
/// custom palette gets the same layering.
public struct Theme: Equatable, Sendable {
    public struct Base: Equatable, Sendable {
        public var background, text, accent, warning, success, error: RGB
        public var keyword, string, comment, number, type, function, link: RGB

        public init(background: RGB, text: RGB, accent: RGB, warning: RGB, success: RGB, error: RGB,
                    keyword: RGB, string: RGB, comment: RGB, number: RGB, type: RGB, function: RGB, link: RGB) {
            self.background = background; self.text = text; self.accent = accent
            self.warning = warning; self.success = success; self.error = error
            self.keyword = keyword; self.string = string; self.comment = comment
            self.number = number; self.type = type; self.function = function; self.link = link
        }
    }

    public let id: String
    public let isLight: Bool
    private let foregrounds: [ScreenLine.Style.Foreground: RGB]
    private let backgrounds: [ScreenLine.Style.Background: RGB]

    public init(id: String, base b: Base) {
        self.id = id
        isLight = b.background.luminance > 0.5
        let mix = Self.mix
        foregrounds = [
            .text: b.text, .muted: mix(b.text, b.background, isLight ? 0.30 : 0.35), .dim: mix(b.text, b.background, 0.2),
            .accent: b.accent, .accentHot: mix(b.accent, b.text, 0.3),
            .border: mix(b.background, b.text, 0.2), .borderDim: mix(b.background, b.text, 0.1),
            .warning: b.warning, .success: b.success, .error: b.error, .user: mix(b.text, b.background, 0.08),
            .keyword: b.keyword, .string: b.string, .comment: b.comment, .number: b.number, .type: b.type,
            .function: b.function, .punctuation: mix(b.text, b.background, 0.25), .heading: mix(b.accent, b.text, 0.3),
            .link: b.link, .diffAdd: b.success, .diffDel: b.error,
        ]
        let shade = isLight ? RGB(0, 0, 0) : RGB(255, 255, 255)
        backgrounds = [
            .background: b.background, .surface: mix(b.background, shade, 0.03), .raised: mix(b.background, shade, 0.07),
            .code: isLight ? mix(b.background, shade, 0.04) : mix(b.background, RGB(0, 0, 0), 0.3),
            .selected: mix(b.background, b.accent, isLight ? 0.18 : 0.22),
            .added: mix(b.background, b.success, 0.12), .removed: mix(b.background, b.error, 0.12),
            .user: mix(b.background, b.accent, isLight ? 0.09 : 0.13),
        ]
    }

    public func rgb(_ role: ScreenLine.Style.Foreground) -> RGB { foregrounds[role] ?? RGB(255, 255, 255) }
    public func rgb(_ role: ScreenLine.Style.Background) -> RGB { backgrounds[role] ?? RGB(0, 0, 0) }

    private static func mix(_ a: RGB, _ b: RGB, _ amount: Double) -> RGB {
        func channel(_ x: UInt8, _ y: UInt8) -> UInt8 { UInt8((Double(x) + (Double(y) - Double(x)) * amount).rounded()) }
        return RGB(channel(a.red, b.red), channel(a.green, b.green), channel(a.blue, b.blue))
    }

    // MARK: Built-ins

    private static func hex(_ value: UInt32) -> RGB { RGB(UInt8(value >> 16 & 0xFF), UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)) }

    /// A palette from thirteen hex colours, in the order of `Base`'s fields.
    public static func base(_ c: [UInt32]) -> Base {
        let v = c.map(hex)
        return Base(background: v[0], text: v[1], accent: v[2], warning: v[3], success: v[4], error: v[5], keyword: v[6],
                    string: v[7], comment: v[8], number: v[9], type: v[10], function: v[11], link: v[12])
    }

    // background, text, accent, warning, success, error, keyword, string, comment, number, type, function, link
    public static let builtinBases: [String: Base] = [
        "tessera": base([0x101010, 0xF2F2F2, 0x529CFF, 0xFAC452, 0x6CD28C, 0xFF6666,
                         0xC678DD, 0x98C379, 0x707880, 0xD19A66, 0xE5C07B, 0x61AFEF, 0x56B6C2]),
        "quiet-night": base([0x14161B, 0xD6D9E0, 0x8AA4FF, 0xE6C07B, 0x8CCF9E, 0xF07178,
                             0xB4A0F0, 0x9CCB8C, 0x6A7180, 0xE0A070, 0xE6C88A, 0x82AAFF, 0x7FD1D1]),
        "nord": base([0x2E3440, 0xECEFF4, 0x88C0D0, 0xEBCB8B, 0xA3BE8C, 0xBF616A,
                      0x81A1C1, 0xA3BE8C, 0x616E88, 0xB48EAD, 0x8FBCBB, 0x88C0D0, 0x5E81AC]),
        "catppuccin-mocha": base([0x1E1E2E, 0xCDD6F4, 0x89B4FA, 0xF9E2AF, 0xA6E3A1, 0xF38BA8,
                                  0xCBA6F7, 0xA6E3A1, 0x6C7086, 0xFAB387, 0xF9E2AF, 0x89B4FA, 0x74C7EC]),
        "rose-pine": base([0x191724, 0xE0DEF4, 0xC4A7E7, 0xF6C177, 0x9CCFD8, 0xEB6F92,
                           0x31748F, 0xF6C177, 0x6E6A86, 0xEBBCBA, 0x9CCFD8, 0xEBBCBA, 0xC4A7E7]),
        "adwaita": base([0xFAFAFA, 0x1E1E1E, 0x1C71D8, 0x9C6E03, 0x26A269, 0xC01C28,
                         0x9141AC, 0x26A269, 0x77767B, 0xC64600, 0x1A5FB4, 0x1C71D8, 0x1A5FB4]),
        "solarized-light": base([0xFDF6E3, 0x073642, 0x268BD2, 0xB58900, 0x859900, 0xDC322F,
                                 0x859900, 0x2AA198, 0x93A1A1, 0xD33682, 0xB58900, 0x268BD2, 0x6C71C4]),
        "high-contrast": base([0x000000, 0xFFFFFF, 0x00D7FF, 0xFFFF00, 0x00FF7F, 0xFF5F5F,
                               0xFF87FF, 0x87FF87, 0xBCBCBC, 0xFFAF5F, 0xFFD75F, 0x5FD7FF, 0x5FFFFF]),
    ]

    /// The default dark theme.
    public static let dark = Theme(id: "tessera", base: builtinBases["tessera"]!)
    /// The default light theme.
    public static let light = Theme(id: "adwaita", base: builtinBases["adwaita"]!)

    /// A built-in theme by id, or `nil` when there is none.
    public static func builtin(_ id: String) -> Theme? {
        builtinBases[id].map { Theme(id: id, base: $0) }
    }

    // MARK: Frames

    /// The terminal frame a canvas draws as in this theme. Without colour, highlighted cells fall back to reverse video.
    public func frame(of canvas: ScreenCanvas, monochrome: Bool = false) -> TerminalFrame {
        var frame = TerminalFrame(columns: canvas.width, rows: canvas.height)
        // Neighbours mostly share a style, so its colours are looked up once for a run of cells.
        var run: (role: ScreenLine.Style, style: CellStyle)?
        // The cells are read in place: a copy of each would count references to its strings for every cell of every frame.
        frame.cells.withUnsafeMutableBufferPointer { cells in
            var index = 0
            for row in canvas.rows.indices {
                for column in canvas.rows[row].indices {
                    let role = canvas.rows[row][column].style
                    let style: CellStyle
                    if let run, run.role == role {
                        style = run.style
                    } else {
                        style = self.style(of: role, monochrome: monochrome)
                        run = (role, style)
                    }
                    cells[index].text = canvas.rows[row][column].text
                    cells[index].style = style
                    index += 1
                }
            }
        }
        return frame
    }

    private func style(of role: ScreenLine.Style, monochrome: Bool) -> CellStyle {
        let foreground = role.customForeground ?? rgb(role.foreground)
        var style = CellStyle(foreground: .rgb(foreground), background: .rgb(rgb(role.background ?? .background)))
        if role.isBold { style.attributes.insert(.bold) }
        if role.isItalic { style.attributes.insert(.italic) }
        if role.isUnderlined { style.attributes.insert(.underline) }
        if role.isStruck { style.attributes.insert(.strikethrough) }
        if role.isDim { style.attributes.insert(.dim) }
        style.link = role.link
        if monochrome && role.isHighlighted { style.attributes.insert(.reverse) }
        return style
    }
}

extension SVGRenderer {
    /// A renderer whose default colours are the theme's text and background, with the cursor in its accent colour.
    public init(theme: Theme, title: String? = nil) {
        self.init(foreground: theme.rgb(ScreenLine.Style.Foreground.text), background: theme.rgb(ScreenLine.Style.Background.background),
                  cursorColor: theme.rgb(ScreenLine.Style.Foreground.accent), title: title)
    }
}
