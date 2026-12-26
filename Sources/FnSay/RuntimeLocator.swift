import Foundation

enum RuntimeLocator {
    static func override(_ name: String, in environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        for prefix in ["FNSAY_", "OPEN_TYPELESS_"] {
            if let value = environment[prefix + name], !value.isEmpty { return value }
        }
        return nil
    }

    static func python(environmentName: String) -> URL? {
        let overrideKey: String?
        switch environmentName {
        case ".venv-qwen-mlx": overrideKey = "QWEN_MLX_PYTHON"
        case ".venv-spark": overrideKey = "SPARK_PYTHON"
        default: overrideKey = nil
        }
        if let overrideKey, let explicit = Self.override(overrideKey) {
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
        let home = runtimes.appendingPathComponent("Python")
        environment["PYTHONHOME"] = home.path
        environment["PYTHONNOUSERSITE"] = "1"
        let packages = python.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("packages")
        if FileManager.default.fileExists(atPath: packages.path) {
            // Each worker has its own MLX build; shared modules live under PYTHONHOME.
            environment["PYTHONPATH"] = packages.path
            if environment["SSL_CERT_FILE"] == nil {
                environment["SSL_CERT_FILE"] = home
                    .appendingPathComponent("lib/python3.12/site-packages/certifi/cacert.pem").path
            }
        }
        return environment
    }
}
