import Foundation
#if os(macOS)
import AppKit
#endif

/// External URLs used by Help, About and footer links — single source of truth.
nonisolated enum AppLinks {
    static let brokenice = URL(string: "https://brokenice.it")!
    static let laradeckSite = URL(string: "https://laradeck.brokenice.it")!
    static let contactEmail = URL(string: "mailto:hello@brokenice.it")!
    static let githubRepository = URL(string: "https://github.com/brokenicedev/laradeck")!
    static let githubIssues = URL(string: "https://github.com/brokenicedev/laradeck/issues")!
    static let githubReadme = URL(string: "https://github.com/brokenicedev/laradeck#readme")!
    static let githubReleases = URL(string: "https://github.com/brokenicedev/laradeck/releases")!

    /// Soft update feed — the `version.json` attached to the latest GitHub Release.
    /// Source file: `version.json` (repository root), uploaded by `scripts/release-dmg.sh`.
    static let versionFeed = URL(string: "https://github.com/brokenicedev/laradeck/releases/latest/download/version.json")!

    /// Sparkle appcast — the `appcast.xml` attached to the latest GitHub Release
    /// (must match `SUFeedURL` in Info.plist). Source file: `appcast.xml` (repository root).
    /// Enclosure URLs point at the DMG of the same GitHub Release.
    static let sparkleAppcast = URL(string: "https://github.com/brokenicedev/laradeck/releases/latest/download/appcast.xml")!

    /// Set once the Mac App Store listing exists (also mirrored in `version.json` → `mas_url`).
    static let macAppStorePage: URL? = nil

    static func open(_ url: URL) {
        #if os(macOS)
        NSWorkspace.shared.open(url)
        #endif
    }
}
