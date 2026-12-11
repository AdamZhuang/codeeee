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
                Text("Project")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.secondaryText)
            }

            Spacer()

            if viewModel.project != nil {
                Button {
                    viewModel.compactMiddlePackages.toggle()
                } label: {
                    Image(systemName: viewModel.compactMiddlePackages ? "square.stack.3d.up.fill" : "square.stack.3d.up")
                        .font(.system(size: 11))
                        .foregroundStyle(viewModel.compactMiddlePackages ? palette.accent : palette.secondaryText)
                }
                .buttonStyle(.plain)
                .help(viewModel.compactMiddlePackages
                    ? "Compact Middle Packages: On (click to expand directories level by level)"
                    : "Compact Middle Packages: Off (click to fold single-child package chains like a.b.c)")

                Button {
                    viewModel.showIgnoredDirectories.toggle()
                } label: {
                    Image(systemName: viewModel.showIgnoredDirectories ? "eye" : "eye.slash")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.secondaryText)
                }
                .buttonStyle(.plain)
                .help(viewModel.showIgnoredDirectories
                    ? "Hide .git / target / build / node_modules / JDT LS metadata / *.class"
                    : "Show hidden files & directories (.settings, .classpath, .project, *.class)")

                Button {
                    viewModel.reloadProjectTree()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.secondaryText)
                }
                .buttonStyle(.plain)
                .help("Reload file tree")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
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
