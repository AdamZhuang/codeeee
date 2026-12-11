import CodeViewerCore
import SwiftUI

public struct FileTreeSidebarView: View {
    @Bindable var viewModel: WorkspaceViewModel

    public init(viewModel: WorkspaceViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        let palette = viewModel.activePalette
        VStack(spacing: 0) {
            headerBar(palette: palette)
            palette.border.frame(height: 1)

            if let rootNode = viewModel.rootNode {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        FileTreeRowView(
                            node: rootNode,
                            depth: 0,
                            projectRootPath: viewModel.project?.rootURL.standardizedFileURL.path,
                            selectedURL: viewModel.selectedTreeURL,
                            palette: palette,
                            onSelectFile: { url in
                                viewModel.openFile(url)
                            }
                        )
                    }
                    .padding(.vertical, 6)
                    .padding(.horizontal, 4)
                    .animation(.easeOut(duration: 0.14), value: viewModel.compactMiddlePackages)
                    .animation(.easeOut(duration: 0.14), value: viewModel.sidebarViewMode)
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "folder.badge.questionmark")
                        .font(.system(size: 28))
                        .foregroundStyle(palette.secondaryText)
                    Text("No Project Open")
                        .font(.headline)
                        .foregroundStyle(palette.secondaryText)
                    Button("Open Project…") {
                        viewModel.openProjectPanel()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding()
            }
        }
        .background(palette.sidebarBackground)
    }

    private func headerBar(palette: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if let project = viewModel.project {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(project.name)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.primaryText)
                            .lineLimit(1)
                        HStack(spacing: 4) {
                            Text(project.buildSystem.displayTitle)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(palette.primaryText)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(palette.elevatedBackground, in: Capsule())
                                .overlay(Capsule().stroke(palette.border, lineWidth: 0.75))
                            if !project.detectedMarkers.isEmpty {
                                Text(project.detectedMarkers.map(\.rawValue).joined(separator: ", "))
                                    .font(.system(size: 10))
                                    .foregroundStyle(palette.secondaryText)
                                    .lineLimit(1)
                            }
                        }
                    }
                } else {
                    Text(viewModel.sidebarViewMode.displayTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.secondaryText)
                }

                Spacer()
            }

            if viewModel.project != nil {
                HStack(spacing: 6) {
                    SidebarModeSegmentedControl(
                        selection: $viewModel.sidebarViewMode,
                        palette: palette
                    )

                    Spacer(minLength: 4)

                    SidebarIconToggleButton(
                        systemImage: viewModel.compactMiddlePackages && viewModel.sidebarViewMode == .project
                            ? "square.stack.3d.up.fill"
                            : "square.stack.3d.up",
                        isActive: viewModel.sidebarViewMode == .project && viewModel.compactMiddlePackages,
                        isDisabled: viewModel.sidebarViewMode == .files,
                        palette: palette,
                        helpText: viewModel.sidebarViewMode == .files
                            ? "Compact Middle Packages (switch to Project view to enable)"
                            : (viewModel.compactMiddlePackages
                                ? "Compact Middle Packages: On (click to expand directories level by level)"
                                : "Compact Middle Packages: Off (click to fold single-child package chains like a.b.c)")
                    ) {
                        viewModel.compactMiddlePackages.toggle()
                    }

                    SidebarIconToggleButton(
                        systemImage: "arrow.clockwise",
                        isActive: false,
                        isDisabled: false,
                        palette: palette,
                        helpText: "Reload file tree"
                    ) {
                        viewModel.reloadProjectTree(preserveExpandedState: true)
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }
}

private struct SidebarModeSegmentedControl: View {
    @Binding var selection: SidebarViewMode
    let palette: ThemePalette
    @State private var hoveredMode: SidebarViewMode?

    var body: some View {
        HStack(spacing: 2) {
            ForEach(SidebarViewMode.allCases) { mode in
                let isSelected = (selection == mode)
                let isHovered = (hoveredMode == mode)

                Button {
                    selection = mode
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: mode == .project ? "folder.badge.gearshape" : "folder")
                            .font(.system(size: 10, weight: isSelected ? .semibold : .regular))
                        Text(mode.displayTitle)
                            .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                    }
                    .foregroundStyle(
                        isSelected
                            ? palette.primaryText
                            : (isHovered ? palette.primaryText.opacity(0.88) : palette.secondaryText)
                    )
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 5)
                            .fill(
                                isSelected
                                    ? palette.accent.opacity(0.20)
                                    : (isHovered ? palette.elevatedBackground.opacity(0.85) : Color.clear)
                            )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5)
                            .stroke(
                                isSelected
                                    ? palette.accent.opacity(0.8)
                                    : (isHovered ? palette.border.opacity(0.75) : Color.clear),
                                lineWidth: 1
                            )
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    hoveredMode = hovering ? mode : (hoveredMode == mode ? nil : hoveredMode)
                }
                .help(mode == .project
                    ? "Project View: smart filtering by project type with package folding"
                    : "Files View: full disk directory structure (shows .git, target, *.class, etc.)")
            }
        }
        .padding(2)
        .background(palette.windowBackground, in: RoundedRectangle(cornerRadius: 7))
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .stroke(palette.border, lineWidth: 1)
        )
    }
}

private struct SidebarIconToggleButton: View {
    let systemImage: String
    let isActive: Bool
    let isDisabled: Bool
    let palette: ThemePalette
    let helpText: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: isActive ? .semibold : .regular))
                .foregroundStyle(foregroundColor)
                .frame(width: 24, height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(backgroundColor)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(borderColor, lineWidth: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.45 : 1.0)
        .onHover { hovering in
            isHovered = hovering
        }
        .help(helpText)
    }

    private var foregroundColor: Color {
        if isActive {
            return palette.accent
        }
        if isHovered && !isDisabled {
            return palette.primaryText
        }
        return palette.secondaryText
    }

    private var backgroundColor: Color {
        if isActive {
            return palette.accent.opacity(0.18)
        }
        if isHovered && !isDisabled {
            return palette.elevatedBackground
        }
        return Color.clear
    }

    private var borderColor: Color {
        if isActive {
            return palette.accent.opacity(0.75)
        }
        if isHovered && !isDisabled {
            return palette.border
        }
        return Color.clear
    }
}

private struct FileTreeRowView: View {
    @Bindable var node: FileTreeNode
    let depth: Int
    let projectRootPath: String?
    let selectedURL: URL?
    let palette: ThemePalette
    let onSelectFile: (URL) -> Void

    private var isSelected: Bool {
        selectedURL?.standardizedFileURL == node.url.standardizedFileURL
    }

    private var tooltipText: String {
        let fullPath = node.url.standardizedFileURL.path
        let relative: String
        if let rootPath = projectRootPath {
            let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
            if fullPath.hasPrefix(prefix) {
                relative = String(fullPath.dropFirst(prefix.count))
            } else if fullPath == rootPath {
                relative = node.name
            } else {
                relative = fullPath
            }
        } else {
            relative = fullPath
        }
        if node.isCompacted && relative != node.name {
            return "\(node.name) — \(relative)"
        }
        return relative
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                if node.isDirectory {
                    Image(systemName: node.isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(palette.secondaryText)
                        .frame(width: 12, height: 12)
                } else {
                    Spacer()
                        .frame(width: 12)
                }

                Image(systemName: iconName)
                    .font(.system(size: 12))
                    .foregroundStyle(iconColor)
                    .frame(width: 15)

                Text(node.name)
                    .font(.system(size: 12))
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer(minLength: 4)
            }
            .padding(.leading, CGFloat(depth) * 14 + 6)
            .padding(.trailing, 6)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(isSelected ? palette.selectionFill : Color.clear)
            )
            .contentShape(Rectangle())
            .help(tooltipText)
            .onTapGesture {
                if node.isDirectory {
                    node.toggleExpanded()
                } else {
                    onSelectFile(node.url)
                }
            }

            if node.isDirectory && node.isExpanded {
                ForEach(node.children) { child in
                    FileTreeRowView(
                        node: child,
                        depth: depth + 1,
                        projectRootPath: projectRootPath,
                        selectedURL: selectedURL,
                        palette: palette,
                        onSelectFile: onSelectFile
                    )
                }
            }
        }
    }

    private var iconName: String {
        if node.isDirectory {
            if node.isPackageCompacted {
                return node.isExpanded ? "cube.fill" : "cube"
            }
            return node.isExpanded ? "folder.fill" : "folder"
        }
        let lower = node.name.lowercased()
        if lower.hasSuffix(".java") {
            return "cup.and.saucer.fill"
        }
        if lower == "pom.xml" || lower.hasSuffix(".xml") {
            return "chevron.left.forwardslash.chevron.right"
        }
        if lower.hasSuffix(".gradle") || lower.hasSuffix(".gradle.kts") {
            return "gearshape.fill"
        }
        if lower.hasSuffix(".md") {
            return "doc.richtext"
        }
        if lower.hasSuffix(".json") || lower.hasSuffix(".yml") || lower.hasSuffix(".yaml") || lower.hasSuffix(".properties") {
            return "slider.horizontal.3"
        }
        return "doc.text"
    }

    private var iconColor: Color {
        if node.isDirectory {
            return palette.accent
        }
        let lower = node.name.lowercased()
        if lower.hasSuffix(".java") {
            return .orange
        }
        if lower == "pom.xml" || lower.hasSuffix(".gradle") || lower.hasSuffix(".gradle.kts") {
            return .teal
        }
        return palette.secondaryText
    }
}
