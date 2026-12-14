import Foundation

/// Launch the user's CLI directly. Drain both streams even when one is full, and
/// keep diagnostics in memory only. A CLI's stderr can contain account details.
final class CLIProcess: @unchecked Sendable {
    struct Result: Sendable {
        let status: Int32
        let stdout: Data
        let stderr: Data
    }

    private let process = Process()
    private let lock = NSLock()
    private var stopped = false

    func run(executable: URL, arguments: [String], environment: [String: String],
             input: String = "", timeout: TimeInterval) async throws -> Result {
        try Task.checkCancellation()
        let outcome: Swift.Result<Result, Error> = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(returning: Swift.Result {
                        try self.execute(executable: executable, arguments: arguments,
                                         environment: environment, input: input, timeout: timeout)
                    })
                }
            }
        } onCancel: { self.stop() }
        try Task.checkCancellation()
        return try outcome.get()
    }

    private func stop() {
        lock.lock()
        defer { lock.unlock() }
        stopped = true
        guard process.isRunning else { return }
        let pid = process.processIdentifier
        // Foundation normally creates a process group. Include a CLI's worker
        // when possible, but never signal a process group we don't own.
        let target = getpgid(pid) == pid ? -pid : pid
        kill(target, SIGTERM)
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) { [process] in
            if process.isRunning && process.processIdentifier == pid { kill(target, SIGKILL) }
        }
    }

    private func execute(executable: URL, arguments: [String], environment: [String: String],
                         input: String, timeout: TimeInterval) throws -> Result {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("pipit-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: folder) }
        let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
        process.currentDirectoryURL = folder
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stderr
        lock.lock()
        if stopped { lock.unlock(); throw CancellationError() }
        do { try process.run() }
        catch { lock.unlock(); throw Problem("Couldn’t start \(executable.lastPathComponent). Check its location in Settings.") }
        lock.unlock()
        let timer = DispatchWorkItem { [weak self] in self?.stop() }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)
        defer { timer.cancel() }

        let group = DispatchGroup()
        let out = Capture(), err = Capture()
        out.drain(stdout.fileHandleForReading, limit: 2_000_000, group: group)
        err.drain(stderr.fileHandleForReading, limit: 64_000, group: group)
        let writer = stdin.fileHandleForWriting
        _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
        group.enter()
        DispatchQueue.global().async {
            defer { try? writer.close(); group.leave() }
            if !input.isEmpty { try? writer.write(contentsOf: Data(input.utf8)) }
        }
        process.waitUntilExit()
        guard group.wait(timeout: .now() + 2) == .success else {
            throw Problem("The command didn’t close its output. Try again.")
        }
        lock.lock()
        let timedOut = stopped
        lock.unlock()
        if timedOut { throw Problem("The command took too long. Try again or check your sign-in in Terminal.") }
        guard !out.truncated else { throw Problem("The response was too long. Try a shorter request.") }
        return Result(status: process.terminationStatus, stdout: out.bytes, stderr: err.bytes)
    }

    /// A single reader owns each buffer until the dispatch group has finished.
    private final class Capture: @unchecked Sendable {
        var bytes = Data()
        var truncated = false

        func drain(_ file: FileHandle, limit: Int, group: DispatchGroup) {
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                defer { try? file.close(); group.leave() }
                while let chunk = try? file.read(upToCount: 16_384), !chunk.isEmpty {
                    let remaining = limit - self.bytes.count
                    self.bytes.append(chunk.prefix(remaining))
                    if chunk.count > remaining { self.truncated = true }
                }
            }
        }
    }
}
