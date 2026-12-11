import CodeViewerCore
import SwiftUI

public struct EmptyProjectView: View {
    let hasProject: Bool
    let projectName: String?
    let onOpenProject: () -> Void

    public init(
        hasProject: Bool,
        projectName: String?,
        onOpenProject: @escaping () -> Void
    ) {
        self.hasProject = hasProject
        self.projectName = projectName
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
                Text("Select a source file from the left tree to inspect it in read-only Monaco.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Text("Java Code Viewer")
                    .font(.title2.weight(.semibold))
                Text("Open a local Maven or Gradle Java project to browse source files.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Button("Open Project… (⌘O)") {
                    onOpenProject()
                }
                .buttonStyle(.borderedProminent)
            }

            VStack(alignment: .leading, spacing: 6) {
                shortcutRow("Open Project", IDEAShortcut.openProject.displayKeyCombo)
                shortcutRow("Find in Current File", IDEAShortcut.findInFile.displayKeyCombo)
                shortcutRow("Back / Forward", "\(IDEAShortcut.navigateBack.displayKeyCombo)  \(IDEAShortcut.navigateForward.displayKeyCombo)")
                shortcutRow("Go to Line / Column", IDEAShortcut.goToLine.displayKeyCombo)
                shortcutRow("Global Search (Phase 5)", IDEAShortcut.globalSearch.displayKeyCombo)
            }
            .padding(14)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor))
    }

    private func shortcutRow(_ label: String, _ shortcut: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Spacer(minLength: 24)
            Text(shortcut)
                .font(.system(size: 11, design: .monospaced))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.background, in: RoundedRectangle(cornerRadius: 4))
        }
        .frame(width: 280)
    }
}
