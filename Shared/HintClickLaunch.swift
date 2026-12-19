import Foundation

/// 「离线提示点击启动」标记，经 App Group 容器在扩展与主程序之间传递。
///
/// 扩展在拉起主程序前触碰标记文件；主程序据此识别这次启动/reopen 来自提示点击，
/// 保持静默（不打开设置窗口）。标记文件直接位于双方获授权的 App Group 容器内，
/// 不依赖 UserDefaults 的跨进程刷新；只读写文件修改时间，无需解析内容。
enum HintClickLaunch {
    /// 覆盖「退出收尾约 1 秒、启动后菜单刷新前 1-2 秒」空窗的判定窗口
    static let window: TimeInterval = 5

    private static var fileURL: URL? {
        // 与主程序数据库共用同一个 App Group 标识；容器不可用时返回 nil。
        SharedAppGroup.containerURL()?
            .appendingPathComponent("hintClickLaunchAt")
    }

    /// 扩展侧：拉起主程序前调用
    static func mark() {
        guard let url = fileURL else { return }
        FileManager.default.createFile(atPath: url.path, contents: nil)
    }

    /// 主程序侧：是否处于提示点击后的静默窗口
    static func isRecent(now: Date = Date()) -> Bool {
        guard let url = fileURL,
              let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let modifiedAt = attributes[.modificationDate] as? Date
        else { return false }
        return now.timeIntervalSince(modifiedAt) < window
    }
}


/// Shared by both targets so launch markers and the host settings use one ID.
nonisolated enum SharedAppGroup {
    static let identifier = "group.com.journey17.RClick2"

    /// 解析可用的 App Group 容器目录。
    ///
    /// 未配置 App Group 的本地构建（ad-hoc 签名）里，
    /// `containerURL(forSecurityApplicationGroupIdentifier:)` 在 macOS 上仍可能返回
    /// 一个路径，但对应目录并不存在，随后 SwiftData 创建数据库会以 ENOENT 失败。
    /// 因此这里额外确认目录存在且可写，否则返回 nil 让调用方回退到本地存储/defaults。
    static func containerURL(fileManager: FileManager = .default) -> URL? {
        guard let url = fileManager.containerURL(forSecurityApplicationGroupIdentifier: identifier) else {
            return nil
        }
        return isUsableContainer(url, fileManager: fileManager) ? url : nil
    }

    static func isUsableContainer(_ url: URL?, fileManager: FileManager = .default) -> Bool {
        guard let url else { return false }
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return false
        }
        return fileManager.isWritableFile(atPath: url.path)
    }
}
