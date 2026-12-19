import AppKit

/// 剪贴板写入。App 与 Finder Sync 扩展共用，保证在线/离线两条路径语义一致。
enum Clipboard {
    /// 标记剪贴板内容来自 RClick2 的「剪切」。Finder 忽略该类型；主程序据此判断
    /// 「粘贴（移动到此处）」可移动哪些项目，避免把普通 ⌘C 复制的文件误当成剪切移动。
    nonisolated static var cutMarkerType: NSPasteboard.PasteboardType {
        NSPasteboard.PasteboardType("com.journey17.RClick2.cut-files")
    }

    /// 复制多个路径：一行一个，同时写入文件 URL，粘到 Finder 里可以直接得到这些文件。
    ///
    /// 只有第一个 pasteboard item 带 `.string`（整段多行文本）。文本编辑器读取的是
    /// first item 的字符串；如果每个 item 都带文本，部分应用会把内容重复粘贴。
    nonisolated static func copyPaths(_ paths: [String], to pasteboard: NSPasteboard = .general) {
        guard !paths.isEmpty else { return }
        let decoded = paths.map { $0.removingPercentEncoding ?? $0 }
        let text = decoded.joined(separator: "\n")

        let items = decoded.enumerated().map { index, path -> NSPasteboardItem in
            let item = NSPasteboardItem()
            item.setString(URL(fileURLWithPath: path).absoluteString, forType: .fileURL)
            if index == 0 {
                item.setString(text, forType: .string)
            }
            return item
        }

        pasteboard.clearContents()
        pasteboard.writeObjects(items)
    }

    /// 复制多个文件名（不含路径），一行一个。只写文本——写成文件 URL 会让
    /// 粘到 Finder 的行为变成复制文件，与「复制文件名」的语义不符。
    nonisolated static func copyFileNames(_ paths: [String], to pasteboard: NSPasteboard = .general) {
        let names = paths
            .map { URL(fileURLWithPath: $0.removingPercentEncoding ?? $0).lastPathComponent }
            .filter { !$0.isEmpty }
        guard !names.isEmpty else { return }

        pasteboard.clearContents()
        pasteboard.setString(names.joined(separator: "\n"), forType: .string)
    }

    /// 剪切多个文件/文件夹：只写文件 URL（不带文本）。到 Finder 目标目录按 ⌥⌘V
    /// 即可移动这些项；普通的 ⌘V 仍然是复制。实际移动由 Finder 完成，所以不需要
    /// 目标目录的沙盒授权。
    nonisolated static func cutFiles(_ paths: [String], to pasteboard: NSPasteboard = .general) {
        let urls = paths
            .map { $0.removingPercentEncoding ?? $0 }
            .filter { !$0.isEmpty }
            .map { URL(fileURLWithPath: $0).absoluteString }
        guard !urls.isEmpty else { return }

        let items = urls.map { url -> NSPasteboardItem in
            let item = NSPasteboardItem()
            item.setString(url, forType: .fileURL)
            item.setString("1", forType: cutMarkerType)
            return item
        }

        pasteboard.clearContents()
        pasteboard.writeObjects(items)
    }

    /// 读取剪贴板中所有文件 URL，并报告是否带有 RClick2 的剪切标记。
    /// 普通 Finder ⌘C 写入的文件 URL 不带标记（粘贴时应复制而不是移动）。
    nonisolated static func filesOnPasteboard(
        from pasteboard: NSPasteboard = .general
    ) -> (paths: [String], hasCutMarker: Bool) {
        let items = pasteboard.pasteboardItems ?? []
        var paths: [String] = []
        var hasCutMarker = false
        for item in items {
            if item.string(forType: cutMarkerType) != nil {
                hasCutMarker = true
            }
            guard let fileURLString = item.string(forType: .fileURL),
                  let url = URL(string: fileURLString),
                  url.isFileURL
            else { continue }
            paths.append(url.path)
        }
        return (paths, hasCutMarker && !paths.isEmpty)
    }

    /// 读取由 RClick2「剪切」写入的文件路径；普通复制的文件 URL 不带标记，返回空。
    nonisolated static func cutFilePaths(from pasteboard: NSPasteboard = .general) -> [String] {
        let snapshot = filesOnPasteboard(from: pasteboard)
        return snapshot.hasCutMarker ? snapshot.paths : []
    }

    nonisolated static func clear(_ pasteboard: NSPasteboard = .general) {
        pasteboard.clearContents()
    }
}
