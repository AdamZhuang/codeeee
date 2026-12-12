import AppKit
import CodeViewerCore
import SwiftUI

public struct KeycapBadgeView: View {
    let text: String
    let palette: ThemePalette

    public init(_ text: String, palette: ThemePalette) {
        self.text = text
        self.palette = palette
    }

    public var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
            .foregroundStyle(palette.primaryText)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(palette.windowBackground, in: RoundedRectangle(cornerRadius: 4))
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(palette.border, lineWidth: 0.9)
            )
    }
}

public struct WelcomeView: View {
    @Bindable var viewModel: WorkspaceViewModel

    public init(viewModel: WorkspaceViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        let palette = viewModel.activePalette
        VStack(spacing: 0) {
            welcomeHeader(palette: palette)
            palette.border.frame(height: 1)

            ZStack {
                palette.editorBackground

                HStack(alignment: .top, spacing: 28) {
                    heroColumn(palette: palette)
                        .frame(width: 370)

                    recentProjectsColumn(palette: palette)
                        .frame(minWidth: 380, maxWidth: 440)
                }
                .padding(.horizontal, 36)
                .padding(.vertical, 32)
                .frame(maxWidth: 880)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(palette.windowBackground)
    }

    private func welcomeHeader(palette: ThemePalette) -> some View {
        HStack(spacing: 10) {
            WelcomeAppIconView(size: 20)
            Text("CodeViewer")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(palette.primaryText)
            Text("Code Reader")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(palette.secondaryText)
                .padding(.horizontal, 6)
                .padding(.vertical, 1.5)
                .background(palette.elevatedBackground, in: Capsule())
                .overlay(Capsule().stroke(palette.border, lineWidth: 0.75))

            Spacer()

            if let banner = viewModel.statusBannerMessage {
                Text(banner)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.primaryText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(palette.accent.opacity(0.22), in: Capsule())
                    .lineLimit(1)
            }

            ThemeControlsView(viewModel: viewModel, palette: palette)
        }
        .padding(.horizontal, 14)
        .frame(height: 42)
        .background(palette.chromeBackground)
    }

    private func heroColumn(palette: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                WelcomeAppIconView(size: 64)
                    .shadow(color: .black.opacity(0.28), radius: 10, y: 4)

                VStack(alignment: .leading, spacing: 4) {
                    Text("CodeViewer")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(palette.primaryText)
                    Text("Fast, read-only multi-language workspace & dependency explorer for Java, Go, Python & Node.js.")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Button {
                    viewModel.openProjectPanel()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "folder.badge.plus")
                            .font(.system(size: 13, weight: .semibold))
                        Text("Open Project…")
                            .font(.system(size: 13, weight: .semibold))
                        Spacer()
                        Text(IDEAShortcut.openProject.displayKeyCombo)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 4))
                    }
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(palette.accent, in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)

                HStack(spacing: 6) {
                    Image(systemName: "arrow.down.doc")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.secondaryText)
                    Text("Drag & drop any Java, Go, Python, or Node.js folder here to open")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.secondaryText)
                }
                .padding(.horizontal, 4)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("KEYBOARD SHORTCUTS (IDEA MACOS)")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.6)
                    .foregroundStyle(palette.secondaryText)

                VStack(spacing: 7) {
                    shortcutKeycapRow("Open Project", keys: [IDEAShortcut.openProject.displayKeyCombo], palette: palette)
                    shortcutKeycapRow("Find in Files / All", keys: [IDEAShortcut.globalSearch.displayKeyCombo, "Double ⇧"], palette: palette)
                    shortcutKeycapRow("Search Files", keys: [IDEAShortcut.searchFiles.displayKeyCombo], palette: palette)
                    shortcutKeycapRow("Go to Declaration", keys: [IDEAShortcut.goToDeclaration.displayKeyCombo, "⌘+Click"], palette: palette)
                    shortcutKeycapRow("Implementations / Super", keys: [IDEAShortcut.goToImplementation.displayKeyCombo, IDEAShortcut.goToSuperMethod.displayKeyCombo], palette: palette)
                    shortcutKeycapRow("Show Usages / Callers", keys: [IDEAShortcut.findUsages.displayKeyCombo], palette: palette)
                    shortcutKeycapRow("Back / Forward", keys: [IDEAShortcut.navigateBack.displayKeyCombo, IDEAShortcut.navigateForward.displayKeyCombo], palette: palette)
                }
                .padding(12)
                .background(palette.elevatedBackground, in: RoundedRectangle(cornerRadius: 9))
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .stroke(palette.border, lineWidth: 1)
                )
            }
        }
    }

    private func shortcutKeycapRow(_ label: String, keys: [String], palette: ThemePalette) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(palette.secondaryText)
                .lineLimit(1)
            Spacer(minLength: 8)
            HStack(spacing: 4) {
                ForEach(keys, id: \.self) { key in
                    KeycapBadgeView(key, palette: palette)
                }
            }
        }
    }

    private func recentProjectsColumn(palette: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Recent Projects")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.primaryText)

                if !viewModel.recentProjects.isEmpty {
                    Text("\(viewModel.recentProjects.count)")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.secondaryText)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(palette.elevatedBackground, in: Capsule())
                        .overlay(Capsule().stroke(palette.border, lineWidth: 0.75))
                }

                Spacer()

                if !viewModel.recentProjects.isEmpty {
                    Button("Clean Missing") {
                        viewModel.pruneInvalidRecentProjects()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(palette.secondaryText)
                    .help("Remove recent projects whose folders no longer exist")
                }
            }

            if viewModel.recentProjects.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 26))
                        .foregroundStyle(palette.secondaryText.opacity(0.65))
                    Text("No Recent Projects")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(palette.primaryText)
                    Text("Projects opened with ⌘O or drag & drop will appear here for one-click reopening.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.secondaryText)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 290)
                .padding(20)
                .background(palette.elevatedBackground, in: RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(palette.border, lineWidth: 1)
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(viewModel.recentProjects) { entry in
                            RecentProjectCardRow(
                                entry: entry,
                                palette: palette,
                                onOpen: { viewModel.openRecentProject(entry) },
                                onRemove: { viewModel.removeRecentProject(path: entry.rootPath) }
                            )
                        }
                    }
                    .padding(6)
                }
                .frame(maxHeight: 356)
                .background(palette.elevatedBackground, in: RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(palette.border, lineWidth: 1)
                )
            }
        }
    }
}

private struct RecentProjectCardRow: View {
    let entry: RecentProjectEntry
    let palette: ThemePalette
    let onOpen: () -> Void
    let onRemove: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            ProjectBadgeAvatar(
                initials: entry.badgeInitials,
                colorHex: entry.badgeColorHex,
                size: 32
            )

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(entry.name)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(palette.primaryText)
                        .lineLimit(1)

                    Text(entry.buildSystem.displayTitle)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(palette.secondaryText)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(palette.windowBackground, in: Capsule())
                        .overlay(Capsule().stroke(palette.border.opacity(0.8), lineWidth: 0.75))
                }

                Text(entry.abbreviatedPath())
                    .font(.system(size: 11))
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.head)
            }

            Spacer(minLength: 6)

            if isHovered {
                Button {
                    onRemove()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.secondaryText)
                        .frame(width: 20, height: 20)
                        .background(palette.chromeBackground, in: Circle())
                }
                .buttonStyle(.plain)
                .help("Remove from Recent Projects")
            } else {
                Text(entry.relativeTimeText())
                    .font(.system(size: 10.5))
                    .foregroundStyle(palette.secondaryText)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(isHovered ? palette.selectionFill.opacity(0.75) : Color.clear)
        )
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture {
            onOpen()
        }
    }
}

private struct WelcomeAppIconView: View {
    let size: CGFloat

    var body: some View {
        if let nsImage = loadAppIconImage() {
            Image(nsImage: nsImage)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else {
            RoundedRectangle(cornerRadius: size * 0.22)
                .fill(Color(hex: "#3574F0"))
                .frame(width: size, height: size)
                .overlay {
                    Image(systemName: "cup.and.saucer.fill")
                        .font(.system(size: size * 0.48))
                        .foregroundStyle(Color.white)
                }
        }
    }

    private func loadAppIconImage() -> NSImage? {
        if let bundledPNG = Bundle.main.resourceURL?.appendingPathComponent("AppIcon-1024.png"),
           let img = NSImage(contentsOf: bundledPNG) {
            return img
        }
        let devAsset = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Assets/AppIcon-1024.png")
        if let img = NSImage(contentsOf: devAsset) {
            return img
        }
        if let appIcon = NSApp?.applicationIconImage, appIcon.isValid {
            return appIcon
        }
        return nil
    }
}
