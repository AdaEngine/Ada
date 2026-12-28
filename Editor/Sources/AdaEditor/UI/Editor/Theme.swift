@_spi(AdaEngine) import AdaEngine

struct EditorThemeColors: Hashable, Sendable {
    var background: Color
    var surface: Color
    var surfaceElevated: Color
    var border: Color
    var text: Color
    var muted: Color
    var blue: Color
    var purple: Color
    var danger: Color

    var controlInfo: Color { Color(red: 141 / 255, green: 180 / 255, blue: 1) }
    var controlPositive: Color { Color(red: 116 / 255, green: 216 / 255, blue: 161 / 255) }
    var controlWarning: Color { Color(red: 237 / 255, green: 186 / 255, blue: 118 / 255) }
    var controlInspect: Color { Color(red: 210 / 255, green: 169 / 255, blue: 250 / 255) }
    var controlDestructive: Color { Color(red: 245 / 255, green: 141 / 255, blue: 146 / 255) }

    static let dark = Self(
        background: Color(red: 30 / 255, green: 31 / 255, blue: 34 / 255),
        surface: Color(red: 39 / 255, green: 41 / 255, blue: 46 / 255),
        surfaceElevated: Color(red: 24 / 255, green: 25 / 255, blue: 29 / 255),
        border: Color(red: 66 / 255, green: 70 / 255, blue: 78 / 255),
        text: Color(red: 223 / 255, green: 225 / 255, blue: 229 / 255),
        muted: Color(red: 139 / 255, green: 145 / 255, blue: 155 / 255),
        blue: Color(red: 53 / 255, green: 116 / 255, blue: 240 / 255),
        purple: Color(red: 177 / 255, green: 98 / 255, blue: 241 / 255),
        danger: Color(red: 240 / 255, green: 92 / 255, blue: 99 / 255)
    )
}

private struct EditorThemeColorsKey: ThemeKey {
    static let defaultValue: EditorThemeColors = .dark
}

extension Theme {
    var editorColors: EditorThemeColors {
        get { self[EditorThemeColorsKey.self] }
        set { self[EditorThemeColorsKey.self] = newValue }
    }

    static var adaEditor: Theme {
        var theme = Theme()
        theme.editorColors = .dark
        theme.textInsertionPointColor = .white
        return theme
    }

    static var mobileStudio: Theme {
        var theme = Self.adaEditor
        theme.editorColors.background = .black
        theme.editorColors.surface = Color(red: 29 / 255, green: 29 / 255, blue: 31 / 255)
        theme.editorColors.surfaceElevated = Color(red: 18 / 255, green: 19 / 255, blue: 22 / 255)
        theme.editorColors.text = .white
        theme.editorColors.muted = Color(red: 151 / 255, green: 152 / 255, blue: 159 / 255)
        return theme
    }
}
