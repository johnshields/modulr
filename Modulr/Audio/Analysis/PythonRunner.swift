/**
 * PythonRunner
 * Launches Python tools and reads the line-based response protocol.
 */

import Foundation

final class PythonRunner {
    static let shared = PythonRunner()

    private let defaults = UserDefaults.standard
    private let kPython = "modulr.pythonPath"

    static func bundledTool(_ name: String) -> String? {
        guard let path = Bundle.main.resourceURL?.appendingPathComponent("runtime/bin/\(name)").path,
              FileManager.default.isExecutableFile(atPath: path) else { return nil }
        return path
    }

    var pythonPath: String {
        get { Self.bundledTool("python3") ?? defaults.string(forKey: kPython) ?? Self.discoveredPython }
        set { defaults.set(newValue, forKey: kPython) }
    }

    static let brewPrefixes = ["/opt/homebrew", "/usr/local"]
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
        let finished = DispatchSemaphore(value: 0)
        task.terminationHandler = { _ in finished.signal() }
        do {
            try task.run()
            finished.wait()
            return task.terminationStatus == 0
        } catch {
            return false
        }
    }

    func scriptURL() -> URL? {
        guard let resources = Bundle.main.resourceURL else { return nil }
        let path = resources.appendingPathComponent("scripts/analyze.py")
        return FileManager.default.fileExists(atPath: path.path) ? path : nil
    }

    func runSync(_ args: [String], stdin: Data? = nil) {
        guard let script = scriptURL() else { return }
        let task = makeProcess(script: script, args: args)
        task.standardOutput = Pipe()
        task.standardError = Pipe()
        let inPipe = stdin == nil ? nil : Pipe()
        if let inPipe { task.standardInput = inPipe }
        do {
            try task.run()
            if let inPipe, let stdin {
                inPipe.fileHandleForWriting.write(stdin)
                try? inPipe.fileHandleForWriting.close()
            }
            task.waitUntilExit()
        } catch {
            print(stdin == nil ? "PythonRunner runSync failed: \(error)" : "PythonRunner runSync stdin failed: \(error)")
        }
    }

    private func makeProcess(script: URL, args: [String]) -> Process {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: pythonPath)
        var environment = AppFeatures.pythonEnvironment
        var options: [String] = []
        if let tools = Self.bundledTool("python3") {
            let bin = URL(fileURLWithPath: tools).deletingLastPathComponent().path
            environment["PATH"] = bin + ":/usr/bin:/bin:/usr/sbin:/sbin"
            environment["NUMBA_CACHE_DIR"] = FileManager.default.temporaryDirectory
                .appendingPathComponent("Modulr/numba").path
            options = ["-E", "-s", "-B"]
        }
        task.arguments = options + [script.path] + args
        task.environment = environment
        return task
    }

    @discardableResult
    func runStreaming(_ args: [String], onLine: @escaping (String) -> Void, onExit: @escaping () -> Void) -> Process? {
        guard let script = scriptURL() else { return nil }
        let task = makeProcess(script: script, args: args)
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = pipe

        ProcessLines.stream(from: pipe, to: onLine)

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

    private func runToExit(_ args: [String], onLine: @escaping (String) -> Void, onExit: @escaping () -> Void) {
        let task = runStreaming(args, onLine: onLine, onExit: onExit)
        if task == nil && scriptURL() == nil { onExit() }
    }

    static func writeRequest(_ request: [String: Any], named name: String) -> URL? {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("modulr-\(name)-\(UUID().uuidString).json")
        guard let data = try? JSONSerialization.data(withJSONObject: request),
              (try? data.write(to: file)) != nil else { return nil }
        return file
    }

    func generatedName(completion: @escaping (String?) -> Void) {
        var found: String?
        runToExit(
            ["--playlist-name"],
            onLine: { line in
                if let name = AnalyzeOutput.fields(line, AnalyzeOutput.playlistName)?.first { found = name }
            },
            onExit: { completion(found) }
        )
    }

    func runJSON(_ args: [String], marker: String, completion: @escaping ([String: Any]?) -> Void) {
        var payload: String?
        runToExit(
            args,
            onLine: { line in
                if line.hasPrefix(marker) { payload = String(line.dropFirst(marker.count)) }
            },
            onExit: { completion(Self.decodeObject(payload)) }
        )
    }

    static func decodeObject(_ payload: String?) -> [String: Any]? {
        guard let payload else { return nil }
        return (try? JSONSerialization.jsonObject(with: Data(payload.utf8))) as? [String: Any]
    }
}
