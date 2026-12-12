import CodeeeeCore
import SwiftUI

public struct StatusBarView: View {
    let viewModel: WorkspaceViewModel

    public init(viewModel: WorkspaceViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        let palette = viewModel.activePalette
        HStack(spacing: 12) {
            if let tab = viewModel.activeTab {
                Text(tab.subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.head)
            } else if let project = viewModel.project {
                Text(project.rootURL.path)
                    .font(.system(size: 11))
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.head)
            } else {
                Text("Ready")
                    .font(.system(size: 11))
                    .foregroundStyle(palette.secondaryText)
            }

            if let banner = viewModel.statusBannerMessage {
                Text(banner)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.primaryText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(palette.accent.opacity(0.22), in: Capsule())
                    .lineLimit(1)
            }

            Spacer()

            if viewModel.project != nil {
                languageServerStatusView(palette: palette)
            }

            if let tab = viewModel.activeTab {
                if let badge = tab.sourceOrigin.badgeLabel {
                    Text(badge)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(tab.sourceOrigin.isDecompiled ? .orange : palette.accent)
                }

                Label("Read-Only", systemImage: "lock.fill")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(palette.secondaryText)

                Text(tab.language.uppercased())
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(palette.secondaryText)

                Text("Ln \(tab.cursorLine), Col \(tab.cursorColumn)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(palette.secondaryText)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 24)
        .background(palette.chromeBackground)
    }

    @ViewBuilder
    private func languageServerStatusView(palette: ThemePalette) -> some View {
        let serverInfo = viewModel.activeServerStatus
        let serverName = serverInfo?.language.serverDisplayName ?? "LSP"
        let status = serverInfo?.status ?? .stopped
        let isSlow = serverInfo.map { viewModel.activeSession?.isSlowStarting(language: $0.language) ?? false } ?? false
        let fullText = serverInfo.map { status.displayText(for: $0.language, isSlowStartup: isSlow) }
            ?? status.displayText(serverName: serverName)

        HStack(spacing: 5) {
            switch status {
            case .starting, .indexing:
                ProgressView()
                    .controlSize(.mini)
                Text(fullText)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(isSlow ? .orange : palette.secondaryText)
                    .lineLimit(1)
            case .ready:
                Circle()
                    .fill(.green)
                    .frame(width: 6, height: 6)
                Text("\(serverName) Ready")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(palette.secondaryText)
            case .unavailable, .failed:
                Circle()
                    .fill(.orange)
                    .frame(width: 6, height: 6)
                Text(fullText)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.orange)
                    .lineLimit(1)
            case .stopped:
                EmptyView()
            }
        }
        .help(fullText)
    }
}
