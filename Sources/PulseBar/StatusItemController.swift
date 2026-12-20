import AppKit
import PulseBarCore
import SwiftUI

@MainActor
final class StatusItemController: NSObject {
    private let model: MonitorModel
    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private var animationTimer: Timer?
    private var frameIndex = 0
    private var settingsWindow: NSWindow?
    private var loadedRunnerID = ""
    private var runnerFrames: [NSImage] = []

    init(model: MonitorModel) {
        self.model = model
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        configureStatusItem()
        configurePopover()
        startAnimation()
    }

    private func configureStatusItem() {
        guard let button = statusItem.button else { return }
        button.image = RunnerArt.frame(0)
        button.imagePosition = .imageLeading
        button.target = self
        button.action = #selector(handleClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.toolTip = "PulseBar"
    }

    private func configurePopover() {
        popover.behavior = .transient
        popover.contentSize = NSSize(width: 400, height: 540)
        popover.contentViewController = NSHostingController(
            rootView: DashboardView(model: model, openSettings: { [weak self] in
                self?.showSettings()
            })
        )
    }

    private func startAnimation() {
        animationTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
    }

    private var lastFrameAt = Date.distantPast

    private func tick() {
        let cpu = model.system.cpu.usagePercent
        let interval = max(0.07, 0.42 - (cpu / 100) * 0.34)
        guard Date().timeIntervalSince(lastFrameAt) >= interval else {
            updateTitle()
            return
        }
        lastFrameAt = Date()
        let frames = currentFrames()
        frameIndex = (frameIndex + 1) % max(frames.count, 1)
        statusItem.button?.image = frames[frameIndex]
        updateTitle()
    }

    private func currentFrames() -> [NSImage] {
        let selected = model.settings.selectedRunnerID
        if selected != loadedRunnerID {
            loadedRunnerID = selected
            frameIndex = 0
            runnerFrames = loadRunnerFrames(id: selected)
        }
        if runnerFrames.isEmpty {
            return (0 ..< 4).map(RunnerArt.frame)
        }
        return runnerFrames
    }

    private func loadRunnerFrames(id: String) -> [NSImage] {
        guard !id.isEmpty, let runner = model.runnerLibrary.runner(id: id) else { return [] }
        let urls = model.runnerLibrary.frameURLs(for: id)
        return urls.compactMap { url in
            guard let image = NSImage(contentsOf: url) else { return nil }
            image.size = runner.pointSize
            image.isTemplate = runner.isTemplate
            return image
        }
    }

    private func updateTitle() {
        guard let button = statusItem.button else { return }
        if model.settings.showCPUPercent {
            button.title = " \(Int(model.system.cpu.usagePercent.rounded()))%"
        } else {
            button.title = ""
        }
    }

    @objc private func handleClick(_ sender: Any?) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp {
            showMenu()
            return
        }
        togglePopover()
    }

    private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func showMenu() {
        let menu = NSMenu()
        menu.addItem(withTitle: "Refresh", action: #selector(refresh), keyEquivalent: "r")
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit PulseBar", action: #selector(quit), keyEquivalent: "q")
        for item in menu.items {
            item.target = self
        }
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func refresh() {
        model.refreshRemote()
    }

    @objc private func openSettings() {
        showSettings()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    func showSettings() {
        popover.performClose(nil)
        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 480, height: 640),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.title = "PulseBar Settings"
            window.contentViewController = NSHostingController(rootView: SettingsView(model: model))
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        } else {
            settingsWindow?.contentViewController = NSHostingController(rootView: SettingsView(model: model))
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
