import AppKit
import Testing

@testable import RClick

/// Copy Path / Copy File Name 现在作用于全部选中项。这里钉住剪贴板的写入形状：
/// 文本是换行连接的完整列表，文件 URL 只给 Copy Path，且完整文本只挂在第一项上。
@MainActor
struct ClipboardTests {
    private func makePasteboard() -> NSPasteboard {
        NSPasteboard(name: .init("RClickTests-\(UUID().uuidString)"))
    }

    @Test func copyPathsWritesEveryPathAsTextAndFileURLs() {
        let pasteboard = makePasteboard()

        Clipboard.copyPaths(["/tmp/a.txt", "/tmp/b.txt"], to: pasteboard)

        #expect(pasteboard.string(forType: .string) == "/tmp/a.txt\n/tmp/b.txt")
        let items = pasteboard.pasteboardItems ?? []
        #expect(items.count == 2)
        #expect(items[0].string(forType: .fileURL) == "file:///tmp/a.txt")
        #expect(items[1].string(forType: .fileURL) == "file:///tmp/b.txt")
    }

    @Test func copyPathsDecodesPercentEncoding() {
        let pasteboard = makePasteboard()

        Clipboard.copyPaths(["/tmp/a%20b.txt"], to: pasteboard)

        #expect(pasteboard.string(forType: .string) == "/tmp/a b.txt")
        #expect(pasteboard.pasteboardItems?.first?.string(forType: .fileURL) == "file:///tmp/a%20b.txt")
    }

    @Test func copyFileNamesWritesOneNamePerLineAndNoFileURLs() {
        let pasteboard = makePasteboard()

        Clipboard.copyFileNames(["/tmp/a.txt", "/tmp/folder/b%20c.md"], to: pasteboard)

        #expect(pasteboard.string(forType: .string) == "a.txt\nb c.md")
        #expect(pasteboard.pasteboardItems?.contains { $0.string(forType: .fileURL) != nil } == false)
    }

    @Test func emptySelectionLeavesThePasteboardUntouched() {
        let pasteboard = makePasteboard()
        pasteboard.clearContents()
        pasteboard.setString("keep", forType: .string)

        Clipboard.copyPaths([], to: pasteboard)
        Clipboard.copyFileNames([], to: pasteboard)
        Clipboard.cutFiles([], to: pasteboard)

        #expect(pasteboard.string(forType: .string) == "keep")
    }

    @Test func cutFilesWritesOnlyFileURLsForEveryItem() {
        let pasteboard = makePasteboard()

        Clipboard.cutFiles(["/tmp/a.txt", "/tmp/folder/b%20c.md"], to: pasteboard)

        let items = pasteboard.pasteboardItems ?? []
        #expect(items.count == 2)
        #expect(items[0].string(forType: .fileURL) == "file:///tmp/a.txt")
        #expect(items[1].string(forType: .fileURL) == "file:///tmp/folder/b%20c.md")
        // 剪切只写文件 URL：粘进文本编辑器不会得到路径，粘进 Finder 才按文件处理。
        #expect(pasteboard.string(forType: .string) == nil)
        #expect(items.allSatisfy { $0.string(forType: Clipboard.cutMarkerType) != nil })
    }

    @Test func cutFilePathsReturnsCutFileURLsAndDecodesSpaces() {
        let pasteboard = makePasteboard()

        Clipboard.cutFiles(["/tmp/a.txt", "/tmp/folder/b%20c.md"], to: pasteboard)

        #expect(Clipboard.cutFilePaths(from: pasteboard) == ["/tmp/a.txt", "/tmp/folder/b c.md"])
    }

    @Test func cutFilePathsIgnoresClipboardWithoutCutMarker() {
        let pasteboard = makePasteboard()

        Clipboard.copyPaths(["/tmp/a.txt"], to: pasteboard)
        #expect(Clipboard.cutFilePaths(from: pasteboard).isEmpty)

        pasteboard.clearContents()
        pasteboard.setString("/tmp/a.txt", forType: .string)
        #expect(Clipboard.cutFilePaths(from: pasteboard).isEmpty)
    }

    @Test func filesOnPasteboardDistinguishesCopiedFilesFromCutFiles() {
        let pasteboard = makePasteboard()

        Clipboard.copyPaths(["/tmp/a.txt"], to: pasteboard)
        let copied = Clipboard.filesOnPasteboard(from: pasteboard)
        #expect(copied.paths == ["/tmp/a.txt"])
        #expect(!copied.hasCutMarker)

        Clipboard.cutFiles(["/tmp/b.txt"], to: pasteboard)
        let cut = Clipboard.filesOnPasteboard(from: pasteboard)
        #expect(cut.paths == ["/tmp/b.txt"])
        #expect(cut.hasCutMarker)
    }
}
