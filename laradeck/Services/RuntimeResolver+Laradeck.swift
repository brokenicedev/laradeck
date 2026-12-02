import DeckProcess
import Foundation

/// LaraDeck additions to DeckKit's `RuntimeResolver`.
extension RuntimeResolver {
    /// Tools shown in Settings → Commands: the suite's tools plus the Laravel installer.
    static let laradeckTools = knownTools + ["laravel"]

    /// Path to `vendor/bin/sail` inside a given project, if present.
    nonisolated func sailBinary(inProject projectPath: String) -> String? {
        let candidate = (projectPath as NSString).appendingPathComponent("vendor/bin/sail")
        return FileManager.default.isExecutableFile(atPath: candidate) ? candidate : nil
    }
}
