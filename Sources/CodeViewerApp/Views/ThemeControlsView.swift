import CodeViewerCore
import SwiftUI

public struct ThemeControlsView: View {
    @Bindable var viewModel: WorkspaceViewModel
    let palette: ThemePalette
    @State private var isThemePopoverPresented = false

    public init(viewModel: WorkspaceViewModel, palette: ThemePalette) {
        self.viewModel = viewModel
        self.palette = palette
    }

    public var body: some View {
        HStack(spacing: 5) {
            Button {
                isThemePopoverPresented.toggle()
            } label: {
                HStack(spacing: 6) {
                    DualThemeSwatchView(palette: palette, size: 10)

                    Text(viewModel.resolvedThemeID.displayName)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.primaryText)
                        .lineLimit(1)

                    if viewModel.themePreference == .followSystem {
                        Text("Auto")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(palette.secondaryText)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(palette.windowBackground, in: Capsule())
                    }

                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(palette.secondaryText)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(palette.elevatedBackground, in: Capsule())
                .overlay(
                    Capsule()
                        .stroke(isThemePopoverPresented ? palette.accent : palette.border, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .help("Choose Editor & UI Theme")
            .popover(isPresented: $isThemePopoverPresented, arrowEdge: .bottom) {
                ThemePickerPopoverView(
                    viewModel: viewModel,
                    activePalette: palette,
                    onClose: { isThemePopoverPresented = false }
                )
            }

            Button {
                viewModel.toggleDarkLightTheme()
            } label: {
                Image(systemName: palette.isDark ? "sun.max.fill" : "moon.stars.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.isDark ? Color(hex: "#E8B349") : Color(hex: "#3574F0"))
                    .frame(width: 24, height: 22)
                    .background(palette.elevatedBackground, in: Capsule())
                    .overlay(
                        Capsule()
                            .stroke(palette.border, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .help(
                palette.isDark
                    ? "Switch to Light Theme (\(viewModel.lastLightThemeID.displayName))"
                    : "Switch to Dark Theme (\(viewModel.lastDarkThemeID.displayName))"
            )
        }
    }
}

public struct DualThemeSwatchView: View {
    let palette: ThemePalette
    let size: CGFloat

    public init(palette: ThemePalette, size: CGFloat) {
        self.palette = palette
        self.size = size
    }

    public var body: some View {
        HStack(spacing: -size * 0.28) {
            Circle()
                .fill(palette.editorBackground)
                .frame(width: size, height: size)
                .overlay(
                    Circle()
                        .stroke(palette.primaryText.opacity(0.32), lineWidth: 0.9)
                )

            Circle()
                .fill(palette.keywordColor)
                .frame(width: size, height: size)
                .overlay(
                    Circle()
                        .stroke(palette.elevatedBackground, lineWidth: 0.9)
                )
        }
    }
}

private struct ThemePickerPopoverView: View {
    @Bindable var viewModel: WorkspaceViewModel
    let activePalette: ThemePalette
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Theme")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(activePalette.primaryText)
                Spacer()
                Text(activePalette.isDark ? "Dark" : "Light")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(activePalette.secondaryText)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(activePalette.windowBackground, in: Capsule())
            }
            .padding(.horizontal, 8)
            .padding(.top, 2)

            sectionHeader("Dark")
            ForEach(AppThemeID.darkThemes) { themeID in
                themeRow(for: themeID)
            }

            activePalette.border.frame(height: 1)
                .padding(.vertical, 2)

            sectionHeader("Light")
            ForEach(AppThemeID.lightThemes) { themeID in
                themeRow(for: themeID)
            }

            activePalette.border.frame(height: 1)
                .padding(.vertical, 2)

            followSystemRow
        }
        .padding(8)
        .frame(width: 264)
        .background(activePalette.elevatedBackground)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 9.5, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(activePalette.secondaryText)
            .padding(.horizontal, 8)
            .padding(.top, 2)
    }

    private func themeRow(for themeID: AppThemeID) -> some View {
        let swatchPalette = AppThemeRegistry.palette(for: themeID)
        let isSelected = viewModel.themePreference == .fixed(themeID)

        return Button {
            viewModel.setThemePreference(.fixed(themeID))
            onClose()
        } label: {
            HStack(spacing: 9) {
                DualThemeSwatchView(palette: swatchPalette, size: 12)

                VStack(alignment: .leading, spacing: 1) {
                    Text(themeID.displayName)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(activePalette.primaryText)
                    Text(themeID.subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(activePalette.secondaryText)
                }

                Spacer()

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(activePalette.accent)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isSelected ? activePalette.selectionFill : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var followSystemRow: some View {
        let isSelected = viewModel.themePreference == .followSystem
        let sysTargetName = viewModel.systemIsDark ? AppThemeID.darcula.displayName : AppThemeID.intellijLight.displayName

        return Button {
            viewModel.setThemePreference(.followSystem)
            onClose()
        } label: {
            HStack(spacing: 9) {
                Image(systemName: "circle.lefthalf.filled")
                    .font(.system(size: 13))
                    .foregroundStyle(activePalette.secondaryText)
                    .frame(width: 21)

                VStack(alignment: .leading, spacing: 1) {
                    Text("Follow System")
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(activePalette.primaryText)
                    Text("Uses \(sysTargetName)")
                        .font(.system(size: 10))
                        .foregroundStyle(activePalette.secondaryText)
                }

                Spacer()

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(activePalette.accent)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isSelected ? activePalette.selectionFill : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
