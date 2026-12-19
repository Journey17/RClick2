import Foundation
import Testing

@testable import RClick

/// Local builds have no App Group provisioning profile. The store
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
        #expect(location.url.path == "/tmp/support/RClick2/RClickDatabase.sqlite")
    }

    @Test func usableContainerRejectsMissingOrNilURL() {
        let missing = FileManager.default.temporaryDirectory
            .appendingPathComponent("rclick2-missing-\(UUID().uuidString)", isDirectory: true)

        #expect(!SharedAppGroup.isUsableContainer(nil))
        #expect(!SharedAppGroup.isUsableContainer(missing))
    }

    @Test func usableContainerAcceptsExistingWritableDirectory() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("rclick2-group-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        #expect(SharedAppGroup.isUsableContainer(directory))
    }
}
