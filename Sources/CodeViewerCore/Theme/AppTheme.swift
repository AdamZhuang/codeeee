import Foundation

public enum AppThemeID: String, CaseIterable, Codable, Sendable, Identifiable {
    case darcula = "darcula"
    case oneDarkPro = "one-dark-pro"
    case githubDark = "github-dark"
    case intellijLight = "intellij-light"
    case githubLight = "github-light"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .darcula: return "Darcula"
        case .oneDarkPro: return "One Dark Pro"
        case .githubDark: return "GitHub Dark"
        case .intellijLight: return "IntelliJ Light"
        case .githubLight: return "GitHub Light"
        }
    }

    public var subtitle: String {
        switch self {
        case .darcula: return "IntelliJ IDEA Classic Dark"
        case .oneDarkPro: return "Atom / VS Code Dark"
        case .githubDark: return "GitHub Dark Default"
        case .intellijLight: return "IntelliJ IDEA Classic Light"
        case .githubLight: return "GitHub Light Default"
        }
    }

    public var isDark: Bool {
        switch self {
        case .darcula, .oneDarkPro, .githubDark:
            return true
        case .intellijLight, .githubLight:
            return false
        }
    }

    public static var darkThemes: [AppThemeID] {
        [.darcula, .oneDarkPro, .githubDark]
    }

    public static var lightThemes: [AppThemeID] {
        [.intellijLight, .githubLight]
    }
}

public enum ThemePreference: Equatable, Hashable, Sendable {
    case followSystem
    case fixed(AppThemeID)

    public var storageValue: String {
        switch self {
        case .followSystem:
            return "follow-system"
        case .fixed(let id):
            return id.rawValue
        }
    }

    public init(storageValue: String?) {
        guard let storageValue else {
            self = .followSystem
            return
        }
        if storageValue == "follow-system" {
            self = .followSystem
            return
        }
        if let themeID = AppThemeID(rawValue: storageValue) {
            self = .fixed(themeID)
            return
        }
        self = .followSystem
    }

    public func resolvedThemeID(systemIsDark: Bool) -> AppThemeID {
        switch self {
        case .followSystem:
            return systemIsDark ? .darcula : .intellijLight
        case .fixed(let themeID):
            return themeID
        }
    }
}

public struct ThemePreferenceStore: Sendable {
    public static let defaultKey = "CodeViewer.ThemePreference"
    private let key: String

    public init(key: String = ThemePreferenceStore.defaultKey) {
        self.key = key
    }

    public func load(from defaults: UserDefaults = .standard) -> ThemePreference {
        ThemePreference(storageValue: defaults.string(forKey: key))
    }

    public func save(_ preference: ThemePreference, to defaults: UserDefaults = .standard) {
        defaults.set(preference.storageValue, forKey: key)
    }
}

public struct MonacoTokenRule: Codable, Equatable, Sendable {
    public let token: String
    public let foreground: String?
    public let fontStyle: String?

    public init(token: String, foreground: String? = nil, fontStyle: String? = nil) {
        self.token = token
        self.foreground = foreground
        self.fontStyle = fontStyle
    }
}

public struct MonacoThemeDefinition: Codable, Equatable, Sendable {
    public let id: String
    public let base: String
    public let inherit: Bool
    public let rules: [MonacoTokenRule]
    public let colors: [String: String]

    public init(
        id: String,
        base: String,
        inherit: Bool = true,
        rules: [MonacoTokenRule],
        colors: [String: String]
    ) {
        self.id = id
        self.base = base
        self.inherit = inherit
        self.rules = rules
        self.colors = colors
    }
}

public struct ThemePalette: Equatable, Sendable {
    public let id: AppThemeID
    public let isDark: Bool

    // Hex strings (#RRGGBB) for SwiftUI shell + Monaco
    public let windowBackgroundHex: String
    public let sidebarBackgroundHex: String
    public let chromeBackgroundHex: String
    public let editorBackgroundHex: String
    public let elevatedBackgroundHex: String
    public let borderHex: String
    public let primaryTextHex: String
    public let secondaryTextHex: String
    public let accentHex: String
    public let selectionFillHex: String
    public let lineHighlightHex: String
    public let editorSelectionHex: String
    public let lineNumberHex: String
    public let lineNumberActiveHex: String
    public let gutterBackgroundHex: String
    public let scrollbarThumbHex: String
    public let scrollbarHoverHex: String

    // Monaco token foreground hex without '#'
    public let keywordHex: String
    public let stringHex: String
    public let numberHex: String
    public let commentHex: String
    public let docCommentHex: String
    public let typeHex: String
    public let annotationHex: String
    public let delimiterHex: String
    public let tagHex: String
    public let attributeHex: String

    public var monacoDefinition: MonacoThemeDefinition {
        let base = isDark ? "vs-dark" : "vs"
        let fgNoHash = primaryTextHex.replacingOccurrences(of: "#", with: "")
        return MonacoThemeDefinition(
            id: id.rawValue,
            base: base,
            inherit: true,
            rules: [
                MonacoTokenRule(token: "", foreground: fgNoHash),
                MonacoTokenRule(token: "identifier", foreground: fgNoHash),
                MonacoTokenRule(token: "keyword", foreground: keywordHex, fontStyle: "bold"),
                MonacoTokenRule(token: "string", foreground: stringHex),
                MonacoTokenRule(token: "string.escape", foreground: keywordHex),
                MonacoTokenRule(token: "number", foreground: numberHex),
                MonacoTokenRule(token: "comment", foreground: commentHex, fontStyle: "italic"),
                MonacoTokenRule(token: "comment.doc", foreground: docCommentHex, fontStyle: "italic"),
                MonacoTokenRule(token: "annotation", foreground: annotationHex),
                MonacoTokenRule(token: "type", foreground: typeHex),
                MonacoTokenRule(token: "delimiter", foreground: delimiterHex),
                MonacoTokenRule(token: "tag", foreground: tagHex),
                MonacoTokenRule(token: "attribute.name", foreground: attributeHex),
                MonacoTokenRule(token: "attribute.value", foreground: stringHex),
                MonacoTokenRule(token: "string.key.json", foreground: annotationHex),
                MonacoTokenRule(token: "string.value.json", foreground: stringHex)
            ],
            colors: [
                "editor.background": editorBackgroundHex,
                "editor.foreground": primaryTextHex,
                "editor.lineHighlightBackground": lineHighlightHex,
                "editor.lineHighlightBorder": "#00000000",
                "editor.selectionBackground": editorSelectionHex,
                "editor.inactiveSelectionBackground": editorSelectionHex + "AA",
                "editorLineNumber.foreground": lineNumberHex,
                "editorLineNumber.activeForeground": lineNumberActiveHex,
                "editorGutter.background": gutterBackgroundHex,
                "editorCursor.foreground": accentHex,
                "editorWidget.background": elevatedBackgroundHex,
                "editorWidget.border": borderHex,
                "editorWidget.foreground": primaryTextHex,
                "input.background": windowBackgroundHex,
                "input.border": borderHex,
                "input.foreground": primaryTextHex,
                "scrollbarSlider.background": scrollbarThumbHex,
                "scrollbarSlider.hoverBackground": scrollbarHoverHex,
                "scrollbarSlider.activeBackground": scrollbarHoverHex
            ]
        )
    }
}

public enum AppThemeRegistry {
    public static func palette(for id: AppThemeID) -> ThemePalette {
        switch id {
        case .darcula:
            return ThemePalette(
                id: .darcula,
                isDark: true,
                windowBackgroundHex: "#2B2B2B",
                sidebarBackgroundHex: "#3C3F41",
                chromeBackgroundHex: "#3C3F41",
                editorBackgroundHex: "#2B2B2B",
                elevatedBackgroundHex: "#3C3F41",
                borderHex: "#515151",
                primaryTextHex: "#A9B7C6",
                secondaryTextHex: "#8C939A",
                accentHex: "#4B6EAF",
                selectionFillHex: "#2F65CA",
                lineHighlightHex: "#323232",
                editorSelectionHex: "#214283",
                lineNumberHex: "#606366",
                lineNumberActiveHex: "#A4A3A3",
                gutterBackgroundHex: "#313335",
                scrollbarThumbHex: "#595B5D80",
                scrollbarHoverHex: "#6C6E70B0",
                keywordHex: "CC7832",
                stringHex: "6A8759",
                numberHex: "6897BB",
                commentHex: "808080",
                docCommentHex: "629755",
                typeHex: "FFC66D",
                annotationHex: "BBB529",
                delimiterHex: "A9B7C6",
                tagHex: "E8BF6A",
                attributeHex: "BABABA"
            )

        case .oneDarkPro:
            return ThemePalette(
                id: .oneDarkPro,
                isDark: true,
                windowBackgroundHex: "#21252B",
                sidebarBackgroundHex: "#21252B",
                chromeBackgroundHex: "#21252B",
                editorBackgroundHex: "#282C34",
                elevatedBackgroundHex: "#282C34",
                borderHex: "#181A1F",
                primaryTextHex: "#ABB2BF",
                secondaryTextHex: "#7F848E",
                accentHex: "#528BFF",
                selectionFillHex: "#3E4451",
                lineHighlightHex: "#2C313C",
                editorSelectionHex: "#3E4451",
                lineNumberHex: "#495162",
                lineNumberActiveHex: "#ABB2BF",
                gutterBackgroundHex: "#282C34",
                scrollbarThumbHex: "#4E566680",
                scrollbarHoverHex: "#5A6375B0",
                keywordHex: "C678DD",
                stringHex: "98C379",
                numberHex: "D19A66",
                commentHex: "5C6370",
                docCommentHex: "7F848E",
                typeHex: "E5C07B",
                annotationHex: "E5C07B",
                delimiterHex: "ABB2BF",
                tagHex: "E06C75",
                attributeHex: "D19A66"
            )

        case .githubDark:
            return ThemePalette(
                id: .githubDark,
                isDark: true,
                windowBackgroundHex: "#010409",
                sidebarBackgroundHex: "#010409",
                chromeBackgroundHex: "#161B22",
                editorBackgroundHex: "#0D1117",
                elevatedBackgroundHex: "#161B22",
                borderHex: "#30363D",
                primaryTextHex: "#E6EDF3",
                secondaryTextHex: "#8B949E",
                accentHex: "#58A6FF",
                selectionFillHex: "#1F6FEB",
                lineHighlightHex: "#161B22",
                editorSelectionHex: "#264F78",
                lineNumberHex: "#6E7681",
                lineNumberActiveHex: "#E6EDF3",
                gutterBackgroundHex: "#0D1117",
                scrollbarThumbHex: "#484F5880",
                scrollbarHoverHex: "#6E7681B0",
                keywordHex: "FF7B72",
                stringHex: "A5D6FF",
                numberHex: "79C0FF",
                commentHex: "8B949E",
                docCommentHex: "8B949E",
                typeHex: "FFA657",
                annotationHex: "D2A8FF",
                delimiterHex: "E6EDF3",
                tagHex: "7EE787",
                attributeHex: "79C0FF"
            )

        case .intellijLight:
            return ThemePalette(
                id: .intellijLight,
                isDark: false,
                windowBackgroundHex: "#F2F2F2",
                sidebarBackgroundHex: "#F2F2F2",
                chromeBackgroundHex: "#F2F2F2",
                editorBackgroundHex: "#FFFFFF",
                elevatedBackgroundHex: "#F7F7F7",
                borderHex: "#D1D1D1",
                primaryTextHex: "#080808",
                secondaryTextHex: "#6C707E",
                accentHex: "#3574F0",
                selectionFillHex: "#3574F0",
                lineHighlightHex: "#FCFAED",
                editorSelectionHex: "#A6D2FF",
                lineNumberHex: "#999999",
                lineNumberActiveHex: "#080808",
                gutterBackgroundHex: "#F7F7F7",
                scrollbarThumbHex: "#A6A6A680",
                scrollbarHoverHex: "#808080B0",
                keywordHex: "0033B3",
                stringHex: "067D17",
                numberHex: "1750EB",
                commentHex: "8C8C8C",
                docCommentHex: "8C8C8C",
                typeHex: "00627A",
                annotationHex: "9E880D",
                delimiterHex: "080808",
                tagHex: "0033B3",
                attributeHex: "174AD4"
            )

        case .githubLight:
            return ThemePalette(
                id: .githubLight,
                isDark: false,
                windowBackgroundHex: "#F6F8FA",
                sidebarBackgroundHex: "#F6F8FA",
                chromeBackgroundHex: "#F6F8FA",
                editorBackgroundHex: "#FFFFFF",
                elevatedBackgroundHex: "#FFFFFF",
                borderHex: "#D0D7DE",
                primaryTextHex: "#1F2328",
                secondaryTextHex: "#656D76",
                accentHex: "#0969DA",
                selectionFillHex: "#0969DA",
                lineHighlightHex: "#F6F8FA",
                editorSelectionHex: "#B6E3FF",
                lineNumberHex: "#8C959F",
                lineNumberActiveHex: "#1F2328",
                gutterBackgroundHex: "#FFFFFF",
                scrollbarThumbHex: "#8C959F66",
                scrollbarHoverHex: "#6E778199",
                keywordHex: "CF222E",
                stringHex: "0A3069",
                numberHex: "0550AE",
                commentHex: "6E7781",
                docCommentHex: "6E7781",
                typeHex: "953800",
                annotationHex: "8250DF",
                delimiterHex: "1F2328",
                tagHex: "116329",
                attributeHex: "0550AE"
            )
        }
    }
}
