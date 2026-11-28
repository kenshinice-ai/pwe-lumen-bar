import Foundation
import Testing
@testable import LumenBarCore

@Suite("The update feed and the old switch")
struct UpdateFeedTests {

    @Test func shippedFeedIsPwestudioOverHTTPS() {
        #expect(UpdateFeed.url.absoluteString == "https://pwestudio.site/updates/lumenbar.xml")
    }

    @Test func overrideAcceptsHTTPSAndLocalHTTPOnly() {
        #expect(UpdateFeed.override(environment: [:]) == nil)
        #expect(UpdateFeed.override(environment: ["PWE_UPDATE_FEED": "https://example.com/a.xml"]) == "https://example.com/a.xml")
        #expect(UpdateFeed.override(environment: ["PWE_UPDATE_FEED": "http://127.0.0.1:8123/a.xml"]) == "http://127.0.0.1:8123/a.xml")
        #expect(UpdateFeed.override(environment: ["PWE_UPDATE_FEED": "http://localhost/a.xml"]) == "http://localhost/a.xml")
        #expect(UpdateFeed.override(environment: ["PWE_UPDATE_FEED": "http://example.com/a.xml"]) == nil)
        #expect(UpdateFeed.override(environment: ["PWE_UPDATE_FEED": "file:///tmp/a.xml"]) == nil)
    }

    @Test func oldConsentIsReadOnceAndRemoved() {
        let suite = "LumenUpdateFeedTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(UpdateFeed.Legacy.takeConsent(from: defaults) == nil)

        defaults.set(true, forKey: UpdateFeed.Legacy.enabledKey)
        defaults.set("1.2.0", forKey: "updateDismissedVersion")
        #expect(UpdateFeed.Legacy.takeConsent(from: defaults) == true)
        #expect(defaults.object(forKey: UpdateFeed.Legacy.enabledKey) == nil)
        #expect(defaults.object(forKey: "updateDismissedVersion") == nil)
        #expect(UpdateFeed.Legacy.takeConsent(from: defaults) == nil)

        defaults.set(false, forKey: UpdateFeed.Legacy.enabledKey)
        #expect(UpdateFeed.Legacy.takeConsent(from: defaults) == false)
    }
}
