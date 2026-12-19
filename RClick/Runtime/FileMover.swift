//
//  FileMover.swift
//  RClick
//
//  「移动到…」的纯计划与执行辅助：目标校验、重名自动改名与逐项移动。
//

import Foundation

/// 移动计划的纯逻辑部分，不直接读写文件系统（存在性检查由调用方注入），便于单测。
nonisolated struct FileMovePlanner {
    struct Item: Equatable, Sendable {
        let source: URL
        let destination: URL
    }

    /// `candidate` 是否就是 `directory` 本身或位于其内部。按路径分量比较，
    /// 避免字符串前缀把 `/Users/a/Projects` 误判为 `/Users/a/Project` 的子路径。
    static func isSameOrDescendant(_ candidate: URL, of directory: URL) -> Bool {
        let candidateParts = candidate.standardizedFileURL.pathComponents
        let directoryParts = directory.standardizedFileURL.pathComponents
        guard candidateParts.count >= directoryParts.count else { return false }
        return Array(candidateParts.prefix(directoryParts.count)) == directoryParts
    }

    /// 已在目标目录内（移动无意义），或目标目录位于待移动文件夹内部（会把文件夹移进自己）。
    static func canMove(source: URL, to destinationDirectory: URL) -> Bool {
        let sourceParentParts = source.deletingLastPathComponent().standardizedFileURL.pathComponents
        let destinationParts = destinationDirectory.standardizedFileURL.pathComponents
        if sourceParentParts == destinationParts {
            return false
        }
        return !isSameOrDescendant(destinationDirectory, of: source)
    }

    /// 目标目录已有同名项时按 Finder 风格追加序号：
    /// 文件 `报表.xlsx` → `报表 2.xlsx`，目录 `archive.v2` → `archive.v2 2`。
    static func uniqueDestinationURL(
        for source: URL,
        in directory: URL,
        isDirectory: Bool,
        fileExists: (URL) -> Bool
    ) -> URL {
        let name = source.lastPathComponent
        let base: String
        let ext: String
        if isDirectory {
            base = name
            ext = ""
        } else {
            let nsName = name as NSString
            let pathExtension = nsName.pathExtension
            base = nsName.deletingPathExtension
            ext = pathExtension.isEmpty ? "" : ".\(pathExtension)"
        }

        var candidate = directory.appendingPathComponent(name)
        var counter = 2
        while fileExists(candidate) {
            let indexedName = ext.isEmpty ? "\(base) \(counter)" : "\(base) \(counter)\(ext)"
            candidate = directory.appendingPathComponent(indexedName)
            counter += 1
        }
        return candidate
    }
}

/// 逐项执行移动。单项失败不影响其余项；`FileManager.moveItem` 跨卷时会先复制再删除。
nonisolated enum FileMoveExecutor {
    struct Failure: Sendable {
        let source: URL
        let reason: String
    }

    static func move(_ items: [FileMovePlanner.Item]) -> [Failure] {
        let fileManager = FileManager.default
        var failures: [Failure] = []
        for item in items {
            do {
                try fileManager.moveItem(at: item.source, to: item.destination)
            } catch {
                failures.append(Failure(source: item.source, reason: error.localizedDescription))
            }
        }
        return failures
    }
}

/// 逐项执行复制（用于粘贴由普通复制写入剪贴板的文件）。单项失败不影响其余项。
nonisolated enum FileCopyExecutor {
    struct Failure: Sendable {
        let source: URL
        let reason: String
    }

    static func copy(_ items: [FileMovePlanner.Item]) -> [Failure] {
        let fileManager = FileManager.default
        var failures: [Failure] = []
        for item in items {
            do {
                try fileManager.copyItem(at: item.source, to: item.destination)
            } catch {
                failures.append(Failure(source: item.source, reason: error.localizedDescription))
            }
        }
        return failures
    }
}
