#if DEBUG
import AppKit
import PipitCore
import SwiftUI

// Render just Pipit's own window for reviewing the layout and README images.
@MainActor enum Snapshots {
    static func take(_ work: Workspace) async {
        do {
            try await Task.sleep(for: .milliseconds(600))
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
            work.reset()
            try await capture("new-dark")
            work.page = .library
            try await capture("library")
            work.showScript = true
            try await Task.sleep(for: .milliseconds(450))
            if let sheet = window.attachedSheet {
                let snap = Process()
                snap.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                snap.arguments = ["-x", "-o", "-l", String(sheet.windowNumber), directory.appendingPathComponent("script.png").path]
                try snap.run()
                snap.waitUntilExit()
            }
            work.showScript = false
            try await Task.sleep(for: .milliseconds(400))
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("Screenshot error: \(error)\n".utf8))
            exit(1)
        }
    }
}
#endif
