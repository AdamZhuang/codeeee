import AppKit
import CodeeeeCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var onShouldTerminate: (() async -> Void)?
    private var didStartCleanupBeforeTerminate = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Apply persisted theme appearance immediately before first frame paints.
        let preference = ThemePreferenceStore().load()
        if case .fixed(let id) = preference {
            NSApplication.shared.appearance = NSAppearance(named: id.isDark ? .darkAqua : .aqua)
        }
        // Ensure foreground GUI activation even when launched via `swift run`.
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !didStartCleanupBeforeTerminate, let onShouldTerminate else {
            return .terminateNow
        }
        didStartCleanupBeforeTerminate = true
        Task { @MainActor in
            await onShouldTerminate()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

@main
struct CodeeeeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var viewModel = WorkspaceViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView(viewModel: viewModel)
                .frame(minWidth: 920, minHeight: 620)
                .preferredColorScheme(viewModel.preferredColorScheme)
                .onAppear {
                    appDelegate.onShouldTerminate = {
                        await viewModel.shutdownAllSessions()
                    }
                    openInitialCLIProjectIfProvided()
                }
        }
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Codeeee") {
                    NSApplication.shared.orderFrontStandardAboutPanel(options: [
                        .applicationName: "Codeeee",
                        .applicationVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0",
                        .credits: NSAttributedString(
                            string: "Fast, read-only multi-language workspace & dependency explorer for Java, Go, Python & Node.js."
                        )
                    ])
                }
            }

            CommandGroup(replacing: .newItem) {
                Button("Open Project…") {
                    viewModel.openProjectPanel()
                }
                .keyboardShortcut("o", modifiers: .command)

                Button("Close Project") {
                    viewModel.closeActiveProject()
                }
                .disabled(viewModel.activeSession == nil)

                Divider()

                Button("Close Tab") {
                    viewModel.closeActiveTab()
                }
                .keyboardShortcut("w", modifiers: .command)
                .disabled(viewModel.activeTab == nil)

                let tabAvailability = viewModel.tabActionAvailability()

                Button("Close Other Tabs") {
                    if let activeID = viewModel.activeTabID {
                        viewModel.closeOtherTabs(keeping: activeID)
                    }
                }
                .disabled(!tabAvailability.canCloseOthers)

                Button("Close Tabs to the Left") {
                    if let activeID = viewModel.activeTabID {
                        viewModel.closeTabsToLeft(of: activeID)
                    }
                }
                .disabled(!tabAvailability.canCloseToLeft)

                Button("Close Tabs to the Right") {
                    if let activeID = viewModel.activeTabID {
                        viewModel.closeTabsToRight(of: activeID)
                    }
                }
                .disabled(!tabAvailability.canCloseToRight)

                if tabAvailability.hasPinnedTabs {
                    Button("Close Unpinned Tabs") {
                        viewModel.closeAllTabs(includingPinned: false)
                    }
                    .disabled(!tabAvailability.canCloseUnpinned)

                    Button("Close All Tabs (Including Pinned)") {
                        viewModel.closeAllTabs(includingPinned: true)
                    }
                    .disabled(viewModel.tabs.isEmpty)
                } else {
                    Button("Close All Tabs") {
                        viewModel.closeAllTabs(includingPinned: true)
                    }
                    .disabled(viewModel.tabs.isEmpty)
                }

                Divider()

                Button(viewModel.activeTab?.isPinned == true ? "Unpin Active Tab" : "Pin Active Tab") {
                    if let activeID = viewModel.activeTabID {
                        viewModel.togglePinTab(id: activeID)
                    }
                }
                .disabled(viewModel.activeTab == nil)
            }

            CommandGroup(after: .textEditing) {
                Divider()

                Button("Find in Current File…") {
                    viewModel.triggerFindInFile()
                }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(viewModel.activeTab == nil)

                Button("Find Next") {
                    viewModel.findNext()
                }
                .keyboardShortcut("g", modifiers: .command)
                .disabled(viewModel.activeTab == nil)

                Button("Find Previous") {
                    viewModel.findPrevious()
                }
                .keyboardShortcut("g", modifiers: [.command, .shift])
                .disabled(viewModel.activeTab == nil)

                Button("Find in Files…") {
                    viewModel.openGlobalSearch(tab: .findInFiles)
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])

                Button("Search Files…") {
                    viewModel.openGlobalSearch(tab: .files)
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])

                Button("Search Symbols…") {
                    viewModel.openGlobalSearch(tab: .symbols)
                }
                .keyboardShortcut("o", modifiers: [.command, .option])
            }

            CommandMenu("Navigate") {
                Button("Back") {
                    viewModel.goBack()
                }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(!viewModel.navigationHistory.canGoBack)

                Button("Forward") {
                    viewModel.goForward()
                }
                .keyboardShortcut("]", modifiers: .command)
                .disabled(!viewModel.navigationHistory.canGoForward)

                Button("Previous Open Project") {
                    viewModel.switchToPreviousProject()
                }
                .keyboardShortcut("[", modifiers: [.command, .option])
                .disabled(viewModel.sessions.count <= 1)

                Button("Next Open Project") {
                    viewModel.switchToNextProject()
                }
                .keyboardShortcut("]", modifiers: [.command, .option])
                .disabled(viewModel.sessions.count <= 1)

                Divider()

                Button("Go to Line/Column…") {
                    viewModel.isGoToLineSheetPresented = true
                }
                .keyboardShortcut("l", modifiers: .command)
                .disabled(viewModel.activeTab == nil)

                Divider()

                Button("Go to Declaration") {
                    viewModel.goToDefinitionAtCursor()
                }
                .keyboardShortcut("b", modifiers: .command)
                .disabled(viewModel.activeTab == nil)

                Button("Go to Implementation(s)") {
                    viewModel.goToImplementationsAtCursor()
                }
                .keyboardShortcut("b", modifiers: [.command, .option])
                .disabled(viewModel.activeTab == nil)

                Button("Go to Super Method / Class") {
                    viewModel.goToSuperMethodAtCursor()
                }
                .keyboardShortcut("u", modifiers: .command)
                .disabled(viewModel.activeTab == nil)

                Button("Show Usages / Callers") {
                    viewModel.showUsagesAtCursor()
                }
                .keyboardShortcut(KeyEquivalent("\u{F70A}"), modifiers: [.command, .option]) // Option + Cmd + F7
                .disabled(viewModel.activeTab == nil)
            }

            CommandMenu("View") {
                Menu("Theme") {
                    themeMenuButton(
                        title: "Follow System",
                        isSelected: viewModel.themePreference == .followSystem
                    ) {
                        viewModel.setThemePreference(.followSystem)
                    }

                    Divider()

                    ForEach(AppThemeID.darkThemes) { themeID in
                        themeMenuButton(
                            title: themeID.displayName,
                            isSelected: viewModel.themePreference == .fixed(themeID)
                        ) {
                            viewModel.setThemePreference(.fixed(themeID))
                        }
                    }

                    Divider()

                    ForEach(AppThemeID.lightThemes) { themeID in
                        themeMenuButton(
                            title: themeID.displayName,
                            isSelected: viewModel.themePreference == .fixed(themeID)
                        ) {
                            viewModel.setThemePreference(.fixed(themeID))
                        }
                    }
                }

                Divider()

                Menu("Sidebar View") {
                    ForEach(SidebarViewMode.allCases) { mode in
                        themeMenuButton(
                            title: mode.displayTitle,
                            isSelected: viewModel.sidebarViewMode == mode
                        ) {
                            viewModel.sidebarViewMode = mode
                        }
                    }
                }

                Toggle("Compact Middle Packages", isOn: $viewModel.compactMiddlePackages)
                    .disabled(viewModel.sidebarViewMode == .files)

                Divider()

                Button("Select Opened File") {
                    viewModel.selectOpenedFileInSidebar()
                }
                .keyboardShortcut("l", modifiers: [.command, .option])
                .disabled(viewModel.project == nil || viewModel.activeTab == nil)
            }
        }
    }

    @ViewBuilder
    private func themeMenuButton(
        title: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            if isSelected {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
    }

    private func openInitialCLIProjectIfProvided() {
        let args = CommandLine.arguments.dropFirst()
        guard viewModel.project == nil,
              let path = args.first(where: { !$0.hasPrefix("-") })
        else {
            return
        }
        let url = URL(fileURLWithPath: path)
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
            viewModel.openProject(at: url)
        }
    }
}
