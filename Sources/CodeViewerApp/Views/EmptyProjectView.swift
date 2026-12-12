import CodeViewerCore
import SwiftUI

public struct EmptyProjectView: View {
    let hasProject: Bool
    let projectName: String?
    let palette: ThemePalette
    let onOpenProject: () -> Void

    public init(
        hasProject: Bool,
        projectName: String?,
        palette: ThemePalette = AppThemeRegistry.palette(for: .darcula),
        onOpenProject: @escaping () -> Void
    ) {
        self.hasProject = hasProject
        self.projectName = projectName
        self.palette = palette
        self.onOpenProject = onOpenProject
    }

    public var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "curlybraces.square.fill")
                .font(.system(size: 42))
                .foregroundStyle(palette.accent)

            if hasProject {
                Text(projectName ?? "Project")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(palette.primaryText)
                Text("Select a source file from the left tree to inspect it in read-only Monaco.")
                    .font(.subheadline)
                    .foregroundStyle(palette.secondaryText)
            } else {
                Text("CodeViewer")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(palette.primaryText)
                Text("Open a local Java, Go, Python, or Node.js project to browse source files.")
                    .font(.subheadline)
                    .foregroundStyle(palette.secondaryText)

                Button("Open Project… (⌘O)") {
                    onOpenProject()
                }
                .buttonStyle(.borderedProminent)
            }

            VStack(alignment: .leading, spacing: 6) {
                shortcutRow("Find in Files", keys: [IDEAShortcut.globalSearch.displayKeyCombo], palette: palette)
                shortcutRow("Search Files", keys: [IDEAShortcut.searchFiles.displayKeyCombo, "Double ⇧"], palette: palette)
                shortcutRow("Find in Current File", keys: [IDEAShortcut.findInFile.displayKeyCombo], palette: palette)
                shortcutRow("Back / Forward", keys: [IDEAShortcut.navigateBack.displayKeyCombo, IDEAShortcut.navigateForward.displayKeyCombo], palette: palette)
                shortcutRow("Go to Declaration / Usages", keys: [IDEAShortcut.goToDeclaration.displayKeyCombo, IDEAShortcut.findUsages.displayKeyCombo], palette: palette)
                shortcutRow("Implementations / Super", keys: [IDEAShortcut.goToImplementation.displayKeyCombo, IDEAShortcut.goToSuperMethod.displayKeyCombo], palette: palette)
            }
            .padding(14)
            .background(palette.elevatedBackground, in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(palette.border, lineWidth: 1)
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.editorBackground)
    }

    private func shortcutRow(_ label: String, keys: [String], palette: ThemePalette) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(palette.secondaryText)
            Spacer(minLength: 24)
            HStack(spacing: 4) {
                ForEach(keys, id: \.self) { key in
                    KeycapBadgeView(key, palette: palette)
                }
            }
        }
        .frame(width: 340)
    }
}
