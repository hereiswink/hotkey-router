import Foundation
import Testing
@testable import RouterMonitor

struct SparkleTests {
    @MainActor @Test func publicFeedRequiresSignedUpdates() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appending(path: "Resources/Sparkle.plist"))
        let config = try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        #expect(config["SUFeedURL"] as? String == "https://raw.githubusercontent.com/hereiswink/HotkeyRouter-Releases/main/appcast.xml")
        #expect(SoftwareUpdate.releases.absoluteString == "https://github.com/hereiswink/HotkeyRouter-Releases/releases")
        let key = try #require(config["SUPublicEDKey"] as? String)
        #expect(Data(base64Encoded: key)?.count == 32)
        for name in ["SUEnableAutomaticChecks", "SUAutomaticallyUpdate", "SURequireSignedFeed",
                     "SURequireFeedBundleIdentifier", "SUVerifyUpdateBeforeExtraction"] {
            #expect(config[name] as? Bool == true)
        }
        #expect(config["SUAllowsPackageUpdates"] as? Bool == false)
    }
}
