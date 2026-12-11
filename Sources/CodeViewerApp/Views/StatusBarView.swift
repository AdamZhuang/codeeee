import CodeViewerCore
import SwiftUI

public struct StatusBarView: View {
    let viewModel: WorkspaceViewModel

    public init(viewModel: WorkspaceViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        HStack(spacing: 12) {
            if let tab = viewModel.activeTab {
                Text(tab.subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.head)
            } else if let project = viewModel.project {
                Text(project.rootURL.path)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.head)
            } else {
                Text("Ready")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            if let banner = viewModel.statusBannerMessage {
                Text(banner)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.14), in: Capsule())
                    .lineLimit(1)
            }

            Spacer()

            if viewModel.project != nil {
                jdtlsStatusView
            }

            if let tab = viewModel.activeTab {
                if let badge = tab.sourceOrigin.badgeLabel {
                    Text(badge)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(tab.sourceOrigin.isDecompiled ? .orange : .blue)
                }

                Label("Read-Only", systemImage: "lock.fill")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)

                Text(tab.language.uppercased())
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)

                Text("Ln \(tab.cursorLine), Col \(tab.cursorColumn)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 24)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    @ViewBuilder
    private var jdtlsStatusView: some View {
        HStack(spacing: 5) {
            switch viewModel.jdtlsStatus {
            case .starting, .indexing:
                ProgressView()
                    .controlSize(.mini)
                Text(viewModel.jdtlsStatus.displayText)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            case .ready:
                Circle()
                    .fill(.green)
                    .frame(width: 6, height: 6)
                Text("JDT LS Ready")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
            case .unavailable, .failed:
                Circle()
                    .fill(.orange)
                    .frame(width: 6, height: 6)
                Text(viewModel.jdtlsStatus.displayText)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.orange)
                    .lineLimit(1)
            case .stopped:
                EmptyView()
            }
        }
        .help(viewModel.jdtlsStatus.displayText)
    }
}
