import AppKit
import SwiftUI

final class FTPBeamAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct FTPBeamApp: App {
    @NSApplicationDelegateAdaptor(FTPBeamAppDelegate.self) private var appDelegate
    @State private var coordinator = AppCoordinator()

    var body: some Scene {
        Window("FTP Beam", id: "main") {
            MainSplitView(coordinator: coordinator)
                .task {
                    await coordinator.loadInitialData()
                }
        }
        .defaultSize(width: 1120, height: 700)
        .commands {
            CommandGroup(replacing: .newItem) {}

            CommandMenu("File") {
                Button("New Folder") {
                    coordinator.triggerNewFolder()
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(coordinator.activePane.mode.isBookmarks)

                Divider()

                Button("Get Info") {
                    coordinator.triggerGetInfo()
                }
                .keyboardShortcut("i", modifiers: .command)
                .disabled(coordinator.activePane.mode.isBookmarks || coordinator.activePane.selectedItems.isEmpty)

                Button("Copy Path") {
                    coordinator.copyActivePaths()
                }
                .keyboardShortcut("c", modifiers: [.command, .option])
                .disabled(coordinator.activePane.mode.isBookmarks)

                Divider()

                Button("Delete") {
                    coordinator.triggerDelete()
                }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(coordinator.activePane.mode.isBookmarks || coordinator.activePane.selectedItems.isEmpty)
            }

            CommandMenu("View") {
                Button("Refresh") {
                    coordinator.refreshActivePane()
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(coordinator.activePane.mode.isBookmarks)

                Button(coordinator.settings.showHiddenFiles ? "Hide Hidden Files" : "Show Hidden Files") {
                    coordinator.toggleHiddenFiles()
                }
                .keyboardShortcut(".", modifiers: [.command, .shift])

                Divider()

                Button("Search") {
                    coordinator.triggerSearch()
                }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(coordinator.activePane.mode.isBookmarks)

                Divider()

                Button("Keyboard Shortcuts") {
                    coordinator.showShortcutsSheet = true
                }
                .keyboardShortcut("/", modifiers: .command)
            }
        }

        Settings {
            SettingsView(coordinator: coordinator)
        }
    }
}
