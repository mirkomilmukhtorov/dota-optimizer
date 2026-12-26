import AppKit
import DotaOptimizerCore
import SwiftUI

@main
struct DotaOptimizerAppMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.appearance = NSAppearance(named: .darkAqua)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow?
    private let coordinator = SessionCoordinator()
    private let updater = UpdateManager()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Avoid reserving multi-MB URLCache memory buffers inside a lightweight gaming guard.
        URLCache.shared = URLCache(memoryCapacity: 0, diskCapacity: 0, diskPath: nil)

        coordinator.onRequestDormantWindowRelease = { [weak self] in
            self?.releaseWindowForDormantSession()
        }
        coordinator.onRequestRestoreWindow = { [weak self] in
            self?.showMainWindow()
        }

        setupMainMenu()
        setupWindow()

        let skipAutoLaunch = CommandLine.arguments.contains("--no-autolaunch")
        coordinator.start(triggerAutoLaunch: !skipAutoLaunch)
        updater.checkIfStale()
        showMainWindow()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Keep alive in Dock while a Dota 2 session is active so auto-restore triggers on exit.
        return !coordinator.phase.isSessionActive
    }

    func applicationWillTerminate(_ notification: Notification) {
        coordinator.cleanupOnAppTerminate()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if coordinator.phase.isSessionActive {
            coordinator.setWindowVisible(false)
            releaseWindowForDormantSession()
            return false
        }
        return true
    }

    func windowDidMiniaturize(_ notification: Notification) {
        coordinator.setWindowVisible(false)
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        coordinator.setWindowVisible(true)
    }

    // MARK: - Window Setup (Seamless Obsidian Dark FullSizeContentView)

    private func setupWindow() {
        let contentView = ContentView(coordinator: coordinator, updater: updater)
        let hosting = NSHostingController(rootView: contentView)

        let styleMask: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        let rect = NSRect(x: 0, y: 0, width: 420, height: 576)
        let win = NSWindow(contentRect: rect, styleMask: styleMask, backing: .buffered, defer: false)

        win.title = "Dota Optimizer"
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        win.isMovableByWindowBackground = true
        win.appearance = NSAppearance(named: .darkAqua)
        win.backgroundColor = NSColor(srgbRed: 0x0B / 255.0, green: 0x0C / 255.0, blue: 0x0F / 255.0, alpha: 1.0)
        win.isReleasedWhenClosed = false
        win.contentViewController = hosting
        win.delegate = self
        win.center()

        window = win
    }

    /// Tears down the SwiftUI hierarchy & Metal window backing store while Dota 2 plays so
    /// Dota Optimizer stays alive as an ultra-lightweight exit guard until the match ends.
    private func releaseWindowForDormantSession() {
        guard let win = window else { return }
        win.delegate = nil
        win.orderOut(nil)
        win.contentViewController = nil
        win.close()
        window = nil
    }

    private func showMainWindow() {
        if window == nil {
            setupWindow()
        }
        coordinator.setWindowVisible(true)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Main Menu (Cmd+R / Cmd+F / Cmd+W / Cmd+Q)

    private func setupMainMenu() {
        let mainMenu = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Dota Optimizer")

        let launchItem = NSMenuItem(title: "Optimize & Launch Dota 2", action: #selector(onMenuOptimize), keyEquivalent: "r")
        launchItem.target = self
        appMenu.addItem(launchItem)

        let restoreItem = NSMenuItem(title: "Restore Session", action: #selector(onMenuRestore), keyEquivalent: "e")
        restoreItem.target = self
        appMenu.addItem(restoreItem)

        let fanItem = NSMenuItem(title: "Open Macs Fan Control", action: #selector(onMenuMacsFan), keyEquivalent: "f")
        fanItem.target = self
        appMenu.addItem(fanItem)

        let updateItem = NSMenuItem(title: "Check for Updates…", action: #selector(onMenuCheckUpdates), keyEquivalent: "u")
        updateItem.target = self
        appMenu.addItem(updateItem)

        appMenu.addItem(.separator())

        let closeItem = NSMenuItem(title: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        appMenu.addItem(closeItem)

        let quitItem = NSMenuItem(title: "Quit Dota Optimizer", action: #selector(onMenuQuit), keyEquivalent: "q")
        quitItem.target = self
        appMenu.addItem(quitItem)

        appItem.submenu = appMenu
        mainMenu.addItem(appItem)
        NSApp.mainMenu = mainMenu
    }

    @objc private func onMenuOptimize() {
        showMainWindow()
        Task { await coordinator.optimizeAndLaunch() }
    }

    @objc private func onMenuRestore() {
        showMainWindow()
        Task { await coordinator.restoreSession(manual: true) }
    }

    @objc private func onMenuMacsFan() {
        coordinator.openMacsFanControl()
    }

    @objc private func onMenuCheckUpdates() {
        showMainWindow()
        updater.checkForUpdates(userInitiated: true)
    }

    @objc private func onMenuQuit() {
        if coordinator.phase.isSessionActive {
            Task {
                await coordinator.restoreSession(manual: true)
                NSApp.terminate(nil)
            }
        } else {
            NSApp.terminate(nil)
        }
    }
}
