import CodeViewerCore
import SwiftUI

public struct FileTreeSidebarView: View {
    @Bindable var viewModel: WorkspaceViewModel

    public init(viewModel: WorkspaceViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            if let rootNode = viewModel.rootNode {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        FileTreeRowView(
                            node: rootNode,
                            depth: 0,
                            selectedURL: viewModel.selectedTreeURL,
                            onSelectFile: { url in
                                viewModel.openFile(url)
                            }
                        )
                    }
                    .padding(.vertical, 6)
                    .padding(.horizontal, 4)
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "folder.badge.questionmark")
                        .font(.system(size: 28))
                        .foregroundStyle(.secondary)
                    Text("No Project Open")
                        .font(.headline)
                        .foregroundStyle(.secondary)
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
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            if let project = viewModel.project {
                VStack(alignment: .leading, spacing: 2) {
                    Text(project.name)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        Text(project.buildSystem.displayTitle)
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(.quaternary, in: Capsule())
                        if !project.detectedMarkers.isEmpty {
                            Text(project.detectedMarkers.map(\.rawValue).joined(separator: ", "))
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            } else {
                Text("Project")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if viewModel.project != nil {
                Button {
                    viewModel.showIgnoredDirectories.toggle()
                } label: {
                    Image(systemName: viewModel.showIgnoredDirectories ? "eye" : "eye.slash")
                        .font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .help(viewModel.showIgnoredDirectories
                    ? "Hide .git / target / build / node_modules"
                    : "Show hidden build directories")

                Button {
                    viewModel.reloadProjectTree()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11))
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
    let selectedURL: URL?
    let onSelectFile: (URL) -> Void

    private var isSelected: Bool {
        selectedURL?.standardizedFileURL == node.url.standardizedFileURL
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                if node.isDirectory {
                    Image(systemName: node.isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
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
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer(minLength: 4)
            }
            .padding(.leading, CGFloat(depth) * 14 + 6)
            .padding(.trailing, 6)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(isSelected ? Color.accentColor.opacity(0.22) : Color.clear)
            )
            .contentShape(Rectangle())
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
                        selectedURL: selectedURL,
                        onSelectFile: onSelectFile
                    )
                }
            }
        }
    }

    private var iconName: String {
        if node.isDirectory {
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
            return .accentColor
        }
        let lower = node.name.lowercased()
        if lower.hasSuffix(".java") {
            return .orange
        }
        if lower == "pom.xml" || lower.hasSuffix(".gradle") || lower.hasSuffix(".gradle.kts") {
            return .teal
        }
        return .secondary
    }
}
