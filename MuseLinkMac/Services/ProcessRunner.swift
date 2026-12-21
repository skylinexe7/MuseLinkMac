import Foundation

struct CommandResult {
    var status: Int32
    var output: String
    var timedOut: Bool
    var succeeded: Bool { status == 0 && !timedOut }
}

enum ProcessRunner {
    static func run(_ executable: String, _ arguments: [String] = [], timeout: TimeInterval = 12, environment: [String: String] = [:]) async -> CommandResult {
        await Task.detached(priority: .utility) { sync(executable, arguments, timeout: timeout, environment: environment) }.value
    }
    static func sync(_ executable: String, _ arguments: [String] = [], timeout: TimeInterval = 12, environment: [String: String] = [:]) -> CommandResult {
        let p = Process(); p.executableURL = URL(fileURLWithPath: executable); p.arguments = arguments
        p.environment = ProcessInfo.processInfo.environment.merging(["LC_ALL": "C", "LANG": "C"]) { _, new in new }.merging(environment) { _, new in new }
        p.standardInput = FileHandle.nullDevice
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = pipe
        do { try p.run() } catch { return .init(status: -1, output: error.localizedDescription, timedOut: false) }
        let lock = NSLock(); var expired = false
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        timer.schedule(deadline: .now() + timeout)
        timer.setEventHandler {
            lock.lock(); expired = true; lock.unlock()
            if p.isRunning { p.terminate() }
            DispatchQueue.global().asyncAfter(deadline: .now() + 1) { if p.isRunning { kill(p.processIdentifier, SIGKILL) } }
        }
        timer.resume()
        // Drain concurrently so a verbose helper cannot fill the pipe while we wait.
        let readLock = NSLock(); var data = Data()
        let reader = DispatchWorkItem {
            let chunk = pipe.fileHandleForReading.readDataToEndOfFile()
            readLock.lock(); data.append(chunk); readLock.unlock()
        }
        DispatchQueue.global(qos: .utility).async(execute: reader)
        p.waitUntilExit(); reader.wait(); timer.cancel()
        lock.lock(); let timedOut = expired; lock.unlock()
        readLock.lock(); let output = String(data: data, encoding: .utf8) ?? ""; readLock.unlock()
        return .init(status: p.terminationStatus, output: output, timedOut: timedOut)
    }
}
