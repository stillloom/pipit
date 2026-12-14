#if DEBUG
import AppKit
import PipitCore
import SwiftUI

// Render just Pipit's own window for reviewing the layout and README images.
@MainActor enum Snapshots {
    private static var started = false

    static func take(_ work: Workspace) async {
        guard !started else { return }
        started = true
        do {
            try await Task.sleep(for: .milliseconds(600))
            if CommandLine.arguments.contains("--check-relaunch") {
                let running = work.menuBar.running.values
                guard running.count == 2, running.contains(where: { $0.output != nil }),
                      running.contains(where: { $0.pin.script == .example && $0.menu != nil }) else {
                    throw Problem("The saved widgets did not start on launch.")
                }
                print("Relaunch restored both widgets.")
                NSApp.terminate(nil)
                return
            }
            guard let window = NSApp.windows.first(where: { $0.title == "Pipit" }) ?? NSApp.mainWindow,
                  let view = window.contentView else { throw Problem("No window") }
            let directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent(".build/screens")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            func capture(_ name: String) async throws {
                try await Task.sleep(for: .milliseconds(500))
                view.layoutSubtreeIfNeeded()
                view.displayIfNeeded()
                let destination = directory.appendingPathComponent(name + ".png")
                let photo = Process()
                photo.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                photo.arguments = ["-x", "-o", "-l", String(window.windowNumber), destination.path]
                try photo.run()
                photo.waitUntilExit()
                if photo.terminationStatus == 0 { return }
                guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { throw Problem("No bitmap") }
                view.cacheDisplay(in: view.bounds, to: bitmap)
                guard let bytes = bitmap.representation(using: .png, properties: [:]) else { throw Problem("No PNG") }
                try bytes.write(to: destination)
            }
            NSApp.setActivationPolicy(.regular)
            window.setContentSize(NSSize(width: 760, height: 510))
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            NSApp.appearance = NSAppearance(named: .aqua)
            window.appearance = NSAppearance(named: .aqua)
            work.reset()
            try await capture("new")
            work.page = .gallery
            try await capture("gallery")
            work.page = .new
            work.prompt = "Time in Tokyo and London"
            work.make()
            try await Task.sleep(for: .milliseconds(500))
            guard work.saved.count == 1, work.output != nil else { throw Problem("Wish did not produce a widget") }
            try await capture("clock")
            work.toggleTrial()
            guard work.trying, work.trial.title != nil, work.trial.title == work.output?.title else { throw Problem("Status item mismatch") }
            print("Status item matches the script.")
            work.endTrial()
            NSApp.appearance = NSAppearance(named: .darkAqua)
            window.appearance = NSAppearance(named: .darkAqua)
            try await capture("clock-dark")
            work.install()
            guard let clock = work.pin, let clockLive = work.live,
                  clockLive.title == work.output?.title, !work.showHost else {
                throw Problem("The clock didn’t appear in the menu bar.")
            }
            try await capture("pinned")
            work.setInterval(.five)
            try await Task.sleep(for: .milliseconds(400))
            guard work.pin == clock, work.live == nil else { throw Problem("Editing changed a live widget.") }
            work.install()
            guard work.pin?.id == clock.id, work.pin?.interval == .five, work.menuBar.running.count == 1 else {
                throw Problem("Updating made a second clock.")
            }
            work.reset()
            try await capture("new-dark")
            work.page = .library
            let example = Pin(.script(.example))
            try work.menuBar.save(example)
            try await capture("library")
            guard let live = work.menuBar.running[example.id], live.title?.contains(" of 4 open") == true,
                  live.statusMenu?.item(withTitle: "Refresh") != nil, work.menuBar.running.count == 2 else {
                throw Problem("Couldn’t run the Office Hours script alongside the clock.")
            }
            func captureSheet(_ name: String) async throws {
                try await Task.sleep(for: .milliseconds(900))
                guard let sheet = window.attachedSheet else { throw Problem("No sheet") }
                let snap = Process()
                snap.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                snap.arguments = ["-x", "-o", "-l", String(sheet.windowNumber), directory.appendingPathComponent(name + ".png").path]
                try snap.run()
                snap.waitUntilExit()
            }
            work.showScript = true
            try await captureSheet("script")
            work.showScript = false
            try await Task.sleep(for: .milliseconds(400))
            work.open(example)
            try await captureSheet("script-live")
            work.showScript = false
            try await Task.sleep(for: .milliseconds(400))
            guard let menu = live.statusMenu, let off = menu.item(withTitle: "Turn Off") else { throw Problem("No Turn Off item") }
            menu.performActionForItem(at: menu.index(of: off))
            guard let paused = work.menuBar.pin(example.id), !paused.enabled,
                  work.menuBar.running.count == 1 else { throw Problem("Turn Off did not pause the script.") }
            work.open(paused)
            try await captureSheet("script-edit")
            work.showScript = false
            try await Task.sleep(for: .milliseconds(400))
            work.toggle(paused)
            work.menuBar.stopAll()
            work.menuBar.restore()
            try await Task.sleep(for: .milliseconds(500))
            guard work.menuBar.running.count == 2, work.menuBar.running[example.id]?.menu != nil else {
                throw Problem("The menu bar didn’t restore.")
            }
            if CommandLine.arguments.contains("--subscription-screens") {
                for provider in [Provider.claudeCode, .codex] {
                    work.pendingProvider = provider
                    work.showSettings = true
                    try await captureSheet(provider.id)
                    work.showSettings = false
                    try await Task.sleep(for: .milliseconds(400))
                    window.appearance = NSAppearance(named: .aqua)
                    NSApp.appearance = NSAppearance(named: .aqua)
                }
            }
            Task { @MainActor in
                window.performClose(nil)
                try await Task.sleep(for: .milliseconds(500))
                guard !window.isVisible, let live = work.menuBar.running[example.id], let menu = live.statusMenu,
                      let open = menu.item(withTitle: "Open Pipit") else { exit(2) }
                let last = live.updated
                live.refresh()
                try await Task.sleep(for: .milliseconds(500))
                guard live.updated != last, live.menu != nil else { exit(3) }
                if CommandLine.arguments.contains("--check-timer") {
                    let pulse = Pin(.script(CustomScript(name: "Timer", interval: .seconds, script: "#!/bin/sh\n/bin/date +%s\n")))
                    try work.menuBar.save(pulse)
                    try await Task.sleep(for: .milliseconds(500))
                    let initial = work.menuBar.running[pulse.id]?.menu?.title
                    try await Task.sleep(for: .seconds(11))
                    guard let next = work.menuBar.running[pulse.id]?.menu?.title, initial != nil,
                          next != initial, !window.isVisible else { exit(5) }
                    try work.menuBar.remove(pulse.id)
                    print("Timed refresh passed with the window closed.")
                }
                menu.performActionForItem(at: menu.index(of: open))
                try await Task.sleep(for: .milliseconds(700))
                guard NSApp.windows.contains(where: { $0.title == "Pipit" && $0.isVisible }) else { exit(4) }
                print("Two native widgets, update, pause, resume, restore, refresh while closed and reopen passed.")
                NSApp.terminate(nil)
            }
        } catch {
            FileHandle.standardError.write(Data("Screenshot error: \(error)\n".utf8))
            exit(1)
        }
    }
}
#endif
