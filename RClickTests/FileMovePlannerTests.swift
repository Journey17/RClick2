import Foundation
import Testing

@testable import RClick

/// 「移动到…」的纯逻辑：目标目录校验与重名自动改名。
struct FileMovePlannerTests {
    private let destination = URL(fileURLWithPath: "/tmp/dest", isDirectory: true)

    @Test func keepsOriginalNameWhenNoConflict() {
        let source = URL(fileURLWithPath: "/Users/me/Desktop/report.xlsx")

        let result = FileMovePlanner.uniqueDestinationURL(
            for: source, in: destination, isDirectory: false, fileExists: { _ in false }
        )

        #expect(result.lastPathComponent == "report.xlsx")
        #expect(result.deletingLastPathComponent().path == destination.path)
    }

    @Test func renamesFilesLikeFinderOnConflict() {
        let source = URL(fileURLWithPath: "/Users/me/Desktop/report.xlsx")
        let existing: Set<String> = ["report.xlsx", "report 2.xlsx"]

        let result = FileMovePlanner.uniqueDestinationURL(
            for: source, in: destination, isDirectory: false,
            fileExists: { existing.contains($0.lastPathComponent) }
        )

        #expect(result.lastPathComponent == "report 3.xlsx")
    }

    @Test func appendsIndexToDirectoryNameWithoutSplittingDots() {
        let source = URL(fileURLWithPath: "/Users/me/Desktop/archive.v2", isDirectory: true)
        let existing: Set<String> = ["archive.v2"]

        let result = FileMovePlanner.uniqueDestinationURL(
            for: source, in: destination, isDirectory: true,
            fileExists: { existing.contains($0.lastPathComponent) }
        )

        #expect(result.lastPathComponent == "archive.v2 2")
    }

    @Test func handlesFileWithoutExtension() {
        let source = URL(fileURLWithPath: "/Users/me/Desktop/README")
        let existing: Set<String> = ["README"]

        let result = FileMovePlanner.uniqueDestinationURL(
            for: source, in: destination, isDirectory: false,
            fileExists: { existing.contains($0.lastPathComponent) }
        )

        #expect(result.lastPathComponent == "README 2")
    }

    @Test func detectsDestinationInsideSource() {
        let project = URL(fileURLWithPath: "/Users/me/Desktop/Project", isDirectory: true)

        #expect(FileMovePlanner.isSameOrDescendant(project, of: project))
        #expect(FileMovePlanner.isSameOrDescendant(URL(fileURLWithPath: "/Users/me/Desktop/Project/Sub"), of: project))
        #expect(!FileMovePlanner.isSameOrDescendant(URL(fileURLWithPath: "/Users/me/Desktop/Projects"), of: project))
        #expect(!FileMovePlanner.isSameOrDescendant(URL(fileURLWithPath: "/Users/me/Desktop"), of: project))
    }

    @Test func skipsItemsAlreadyInDestinationOrMovedIntoThemselves() {
        let project = URL(fileURLWithPath: "/Users/me/Desktop/Project", isDirectory: true)
        let file = URL(fileURLWithPath: "/Users/me/Desktop/report.txt")

        #expect(!FileMovePlanner.canMove(source: file, to: URL(fileURLWithPath: "/Users/me/Desktop", isDirectory: true)))
        #expect(!FileMovePlanner.canMove(source: project, to: project))
        #expect(!FileMovePlanner.canMove(source: project, to: URL(fileURLWithPath: "/Users/me/Desktop/Project/Sub", isDirectory: true)))
        #expect(FileMovePlanner.canMove(source: file, to: destination))
        #expect(FileMovePlanner.canMove(source: project, to: destination))
    }
}
