import Foundation
import Testing

@testable import RClick

/// Local/unsigned builds have no App Group provisioning profile. The store
/// location helper must prefer the shared container when it exists and fall
/// back to Application Support when it does not.
struct LocalStoreFallbackTests {
    @Test func prefersAppGroupContainerWhenAvailable() {
        let group = URL(fileURLWithPath: "/tmp/group", isDirectory: true)
        let support = URL(fileURLWithPath: "/tmp/support", isDirectory: true)

        let location = SharedDataManager.storeLocation(
            appGroupContainer: group,
            applicationSupportDirectory: support
        )

        #expect(location.usesAppGroup)
        #expect(location.url.path == "/tmp/group/RClickDatabase.sqlite")
    }

    @Test func fallsBackToApplicationSupportWithoutAppGroup() {
        let support = URL(fileURLWithPath: "/tmp/support", isDirectory: true)

        let location = SharedDataManager.storeLocation(
            appGroupContainer: nil,
            applicationSupportDirectory: support
        )

        #expect(!location.usesAppGroup)
        #expect(location.url.path == "/tmp/support/RClick/RClickDatabase.sqlite")
    }
}
