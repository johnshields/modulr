import Foundation

/**
 * PythonRunner
 * Single bridge for all Python script invocations
 * Owns interpreter path, script discovery, subprocess lifecycle
 */
final class PythonRunner {
    static let shared = PythonRunner()

    private let defaults = UserDefaults.standard
    private let kPython = "modulr.pythonPath"

    var pythonPath: String {
        get { defaults.string(forKey: kPython) ?? Self.discoveredPython }
        set { defaults.set(newValue, forKey: kPython) }
    }

    /**
     * Interpreter discovery
     * Homebrew's `python3` tracks the newest release, which can be ahead of the
     * analysis wheels. Picks the newest Homebrew python@3.x that can import the
     * analysis engine, falling back to `python3`. Resolved once per launch.
     */
    private static let brewPrefixes = ["/opt/homebrew", "/usr/local"]
    private static let requiredModule = "essentia"

    private static let discoveredPython: String = {
        let fm = FileManager.default
        var candidates: [(version: [Int], path: String)] = []
        for prefix in brewPrefixes {
            let opt = "\(prefix)/opt"
            guard let names = try? fm.contentsOfDirectory(atPath: opt) else { continue }
            for name in names where name.hasPrefix("python@3.") {
                let version = name.dropFirst("python@".count).split(separator: ".").compactMap { Int($0) }
                let path = "\(opt)/\(name)/bin/python\(version.map(String.init).joined(separator: "."))"
                if version.count == 2, fm.isExecutableFile(atPath: path) {
                    candidates.append((version, path))
                }
            }
        }
        candidates.sort { $0.version.lexicographicallyPrecedes($1.version) }
        for candidate in candidates.reversed() where canImport(requiredModule, with: candidate.path) {
            return candidate.path
        }
        return brewPrefixes.map { "\($0)/bin/python3" }.first { fm.isExecutableFile(atPath: $0) }
            ?? "/usr/bin/python3"
    }()

    private static func canImport(_ module: String, with python: String) -> Bool {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: python)
        task.arguments = ["-I", "-c", "import importlib.util, sys; sys.exit(0 if importlib.util.find_spec(sys.argv[1]) else 1)", module]
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        do {
            try task.run()
            task.waitUntilExit()
            return task.terminationStatus == 0
        } catch {
            return false
        }
    }

    /**
     * Locate analyze.py inside the bundled Resources/scripts.
     * Bundle path keeps the modulr/ package sibling so relative imports resolve.
     */
    func scriptURL() -> URL? {
        guard let resources = Bundle.main.resourceURL else { return nil }
        let path = resources.appendingPathComponent("scripts/analyze.py")
        return FileManager.default.fileExists(atPath: path.path) ? path : nil
    }

    /**
     * Fire-and-wait subprocess. Optional stdin payload. Discards stdout/stderr.
     */
    func runSync(_ args: [String], stdin: Data? = nil) {
        guard let script = scriptURL() else { return }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: pythonPath)
        task.arguments = [script.path] + args
        task.standardOutput = Pipe()
        task.standardError = Pipe()
        if let stdin {
            let inPipe = Pipe()
            task.standardInput = inPipe
            do {
                try task.run()
                inPipe.fileHandleForWriting.write(stdin)
                try? inPipe.fileHandleForWriting.close()
                task.waitUntilExit()
            } catch {
                print("PythonRunner runSync stdin failed: \(error)")
            }
        } else {
            do {
                try task.run()
                task.waitUntilExit()
            } catch {
                print("PythonRunner runSync failed: \(error)")
            }
        }
    }

    /**
     * Streaming subprocess. Caller receives each stdout line on main queue.
     * Returns the Process for cancellation.
     */
    @discardableResult
    func runStreaming(_ args: [String], onLine: @escaping (String) -> Void, onExit: @escaping () -> Void) -> Process? {
        guard let script = scriptURL() else { return nil }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: pythonPath)
        task.arguments = [script.path] + args
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = pipe

        var buffer = ""
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
            DispatchQueue.main.async {
                buffer += chunk
                while let nl = buffer.firstIndex(of: "\n") {
                    let line = String(buffer[..<nl])
                    buffer.removeSubrange(...nl)
                    if !line.isEmpty { onLine(line) }
                }
            }
        }

        task.terminationHandler = { _ in
            DispatchQueue.main.async {
                pipe.fileHandleForReading.readabilityHandler = nil
                onExit()
            }
        }

        do {
            try task.run()
            return task
        } catch {
            DispatchQueue.main.async { onExit() }
            return nil
        }
    }

    /**
     * Long-lived subprocess with an open stdin. Stdout lines arrive on the main
     * queue; stderr is drained separately so it never mixes into the protocol.
     */
    func runSession(_ args: [String], onLine: @escaping (String) -> Void, onExit: @escaping () -> Void) -> PythonSession? {
        guard let script = scriptURL() else { return nil }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: pythonPath)
        task.arguments = [script.path] + args
        let inPipe = Pipe()
        let outPipe = Pipe()
        let errPipe = Pipe()
        task.standardInput = inPipe
        task.standardOutput = outPipe
        task.standardError = errPipe

        var buffer = ""
        outPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
            DispatchQueue.main.async {
                buffer += chunk
                while let nl = buffer.firstIndex(of: "\n") {
                    let line = String(buffer[..<nl])
                    buffer.removeSubrange(...nl)
                    if !line.isEmpty { onLine(line) }
                }
            }
        }
        errPipe.fileHandleForReading.readabilityHandler = { handle in
            _ = handle.availableData
        }

        task.terminationHandler = { _ in
            DispatchQueue.main.async {
                outPipe.fileHandleForReading.readabilityHandler = nil
                errPipe.fileHandleForReading.readabilityHandler = nil
                onExit()
            }
        }

        do {
            try task.run()
            return PythonSession(process: task, input: inPipe.fileHandleForWriting)
        } catch {
            DispatchQueue.main.async { onExit() }
            return nil
        }
    }
}

/**
 * PythonSession
 * Handle for a runSession subprocess: write newline-delimited commands, stop.
 */
final class PythonSession {
    let process: Process
    private let input: FileHandle

    init(process: Process, input: FileHandle) {
        self.process = process
        self.input = input
    }

    func send(_ line: String) {
        guard process.isRunning, let data = (line + "\n").data(using: .utf8) else { return }
        try? input.write(contentsOf: data)
    }

    /**
     * Closing stdin lets the script shut down cleanly; terminate only if it
     * is still running after the grace period.
     */
    func stop(grace: TimeInterval = 3) {
        try? input.close()
        let process = self.process
        DispatchQueue.main.asyncAfter(deadline: .now() + grace) {
            if process.isRunning { process.terminate() }
        }
    }
}
