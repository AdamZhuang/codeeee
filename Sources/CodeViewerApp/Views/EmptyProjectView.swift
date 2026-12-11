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
            Image(systemName: "cup.and.saucer.fill")
                .font(.system(size: 42))
                .foregroundStyle(.orange)

            if hasProject {
                Text(projectName ?? "Java Project")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(palette.primaryText)
                Text("Select a source file from the left tree to inspect it in read-only Monaco.")
                    .font(.subheadline)
                    .foregroundStyle(palette.secondaryText)
            } else {
                Text("Java Code Viewer")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(palette.primaryText)
                Text("Open a local Maven or Gradle Java project to browse source files.")
                    .font(.subheadline)
                    .foregroundStyle(palette.secondaryText)

                Button("Open Project… (⌘O)") {
                    onOpenProject()
                }
                .buttonStyle(.borderedProminent)
            }

            VStack(alignment: .leading, spacing: 6) {
                shortcutRow("Open Project", IDEAShortcut.openProject.displayKeyCombo)
                shortcutRow("Find in Current File", IDEAShortcut.findInFile.displayKeyCombo)
                shortcutRow("Find in Files / Search Files", "\(IDEAShortcut.globalSearch.displayKeyCombo)  \(IDEAShortcut.searchFiles.displayKeyCombo)")
                shortcutRow("Back / Forward", "\(IDEAShortcut.navigateBack.displayKeyCombo)  \(IDEAShortcut.navigateForward.displayKeyCombo)")
                shortcutRow("Go to Declaration / Usages", "\(IDEAShortcut.goToDeclaration.displayKeyCombo)  \(IDEAShortcut.findUsages.displayKeyCombo)")
                shortcutRow("Implementations / Super", "\(IDEAShortcut.goToImplementation.displayKeyCombo)  \(IDEAShortcut.goToSuperMethod.displayKeyCombo)")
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

    private func shortcutRow(_ label: String, _ shortcut: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(palette.secondaryText)
            Spacer(minLength: 24)
            Text(shortcut)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(palette.primaryText)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(palette.windowBackground, in: RoundedRectangle(cornerRadius: 4))
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(palette.border, lineWidth: 0.75)
                )
        }
        .frame(width: 320)
    }
}
