import Foundation

enum RuntimeLocator {
    static func python(environmentName: String) -> URL? {
        let environment = ProcessInfo.processInfo.environment
        let overrideKey: String?
        switch environmentName {
        case ".venv-qwen-mlx": overrideKey = "OPEN_TYPELESS_QWEN_MLX_PYTHON"
        case ".venv-spark": overrideKey = "OPEN_TYPELESS_SPARK_PYTHON"
        default: overrideKey = nil
        }
        if let overrideKey, let explicit = environment[overrideKey], !explicit.isEmpty {
            return URL(fileURLWithPath: explicit)
        }
        if let resources = Bundle.main.resourceURL {
            let bundled = resources
                .appendingPathComponent("Runtimes")
                .appendingPathComponent(environmentName)
                .appendingPathComponent("bin/python")
            if FileManager.default.isExecutableFile(atPath: bundled.path) { return bundled }
        }

        var candidate = Bundle.main.bundleURL
        for _ in 0..<6 {
            let development = candidate.appendingPathComponent("\(environmentName)/bin/python")
            if FileManager.default.isExecutableFile(atPath: development.path) { return development }
            candidate.deleteLastPathComponent()
        }
        return nil
    }

    static func environment(for python: URL, merging values: [String: String]) -> [String: String] {
        var environment = ProcessInfo.processInfo.environment.merging(values) { _, new in new }
        guard let resources = Bundle.main.resourceURL else { return environment }
        let runtimes = resources.appendingPathComponent("Runtimes")
        let pythonPath = python.standardizedFileURL.path
        guard pythonPath.hasPrefix(runtimes.standardizedFileURL.path + "/") else { return environment }
        environment["PYTHONHOME"] = runtimes.appendingPathComponent("Python").path
        return environment
    }
}
