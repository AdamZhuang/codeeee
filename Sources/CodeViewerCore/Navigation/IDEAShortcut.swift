import Foundation

/// Canonical IntelliJ IDEA (macOS default keymap) shortcuts used across menus,
/// global key monitors, and Monaco JS keybindings.
public enum IDEAShortcut: String, CaseIterable, Sendable {
    case openProject
    case closeTab
    case navigateBack
    case navigateForward
    case findInFile
    case findNext
    case findPrevious
    case globalSearch
    case goToLine
    case goToDeclaration
    case goToImplementation
    case goToSuperMethod
    case findUsages

    public var title: String {
        switch self {
        case .openProject: return "Open Project..."
        case .closeTab: return "Close Tab"
        case .navigateBack: return "Back"
        case .navigateForward: return "Forward"
        case .findInFile: return "Find in Current File"
        case .findNext: return "Find Next"
        case .findPrevious: return "Find Previous"
        case .globalSearch: return "Global Search"
        case .goToLine: return "Go to Line/Column..."
        case .goToDeclaration: return "Go to Declaration"
        case .goToImplementation: return "Go to Implementation(s)"
        case .goToSuperMethod: return "Go to Super Method / Class"
        case .findUsages: return "Show Usages / Callers"
        }
    }

    public var displayKeyCombo: String {
        switch self {
        case .openProject: return "⌘O"
        case .closeTab: return "⌘W"
        case .navigateBack: return "⌘["
        case .navigateForward: return "⌘]"
        case .findInFile: return "⌘F"
        case .findNext: return "⌘G"
        case .findPrevious: return "⇧⌘G"
        case .globalSearch: return "⌘⇧F"
        case .goToLine: return "⌘L"
        case .goToDeclaration: return "⌘B"
        case .goToImplementation: return "⌥⌘B"
        case .goToSuperMethod: return "⌘U"
        case .findUsages: return "⌥⌘F7"
        }
    }

    public var isImplemented: Bool {
        switch self {
        case .openProject, .closeTab, .navigateBack, .navigateForward,
             .findInFile, .findNext, .findPrevious, .goToLine,
             .goToDeclaration, .goToImplementation, .goToSuperMethod, .findUsages:
            return true
        case .globalSearch:
            return false
        }
    }
}
