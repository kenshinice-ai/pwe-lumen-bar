import Foundation

/// Where updates come from, for the app's updater (Sparkle, in LumenBarUI) and for
/// `pwelumenctl updatecheck`, which prints what a check sends.
///
/// From 1.2.2 the app updates itself with Sparkle (`07 TOOLS/AUTO-UPDATE.md`). A check is one
/// request for `url`, a feed signed with PWE Tools' EdDSA key; the app installs only an archive
/// whose signature matches the key in its Info.plist and whose code signature has this team.
/// The request carries the app's name and version in its User-Agent, and the Accept-Language
/// header URLSession adds to every request (the system language; measured 2026-11-28 on 1.2.2:
/// `en-AU,en;q=0.9`). System profiling is off. Checks are off until the reader turns them on.
///
/// Until 1.2.1 the app had its own reminder (UpdateCheck, POST to `/app/check` with product,
/// version and macOS version). That endpoint stays on the site for copies not yet updated.
public enum UpdateFeed {
    public static let url = URL(string: "https://pwestudio.site/updates/lumenbar.xml")!

    /// Testing another feed: `PWE_UPDATE_FEED=<url>`, the same variable the other PWE apps use.
    /// Only https, or plain http on this Mac, and it cannot install anyone else's archive: the
    /// EdDSA key and the team still decide.
    public static func override(environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        guard let value = environment["PWE_UPDATE_FEED"]?.trimmingCharacters(in: .whitespaces),
              let url = URL(string: value), let scheme = url.scheme?.lowercased(),
              scheme == "https" || (scheme == "http" && ["127.0.0.1", "localhost"].contains(url.host ?? ""))
        else { return nil }
        return value
    }

    /// The 1.1–1.2.1 reminder's settings, read once by the updater and then removed.
    public enum Legacy {
        /// The Settings switch "Tell me when there is a new version", in the shared suite.
        public static let enabledKey = "updateChecks"
        public static let otherKeys = ["updateLastCheck", "updateDismissedVersion"]

        /// What the reader had agreed to, or nil when there is nothing to migrate.
        /// Removes every old key either way, so this answers once.
        public static func takeConsent(from defaults: UserDefaults = Defaults.shared) -> Bool? {
            let consent = defaults.object(forKey: enabledKey) == nil ? nil : defaults.bool(forKey: enabledKey)
            for key in [enabledKey] + otherKeys { defaults.removeObject(forKey: key) }
            return consent
        }
    }
}
