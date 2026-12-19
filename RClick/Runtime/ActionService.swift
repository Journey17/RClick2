//
//  ActionService.swift
//  RClick
//
//  文件操作 / 动作执行服务。从原 AppDelegate 迁移而来，是主 app 的"动作执行层"。
//  依赖 AppState（只读状态）、PermissionService 与删除确认（经协议注入，可 mock 单测）。
//  注意：第一版不过度拆分，用私有方法 + MARK 分组（FileActions / AppActions / FinderActions / SystemActions）。
//

import AppKit
import ApplicationServices
import Foundation
import os.log

@MainActor
final class ActionService {
    @AppLog(category: "ActionService")
    private var logger

    private let state: ActionStateProviding
    private let permission: PermissionProviding
    private let confirmation: DeleteConfirmationProviding

    init(state: ActionStateProviding, permission: PermissionProviding, confirmation: DeleteConfirmationProviding) {
        self.state = state
        self.permission = permission
        self.confirmation = confirmation
    }

    // MARK: - SystemActions

    /// 复制路径到剪贴板
    /// 复制全部选中项的路径到剪贴板（一行一个），并写入文件 URL。
    /// 与扩展内的离线快链路共用 Clipboard 实现。
    func copyPath(_ target: [String]) {
        Clipboard.copyPaths(target)
    }

    /// 复制全部选中项的文件名（不含路径）到剪贴板，一行一个。
    func copyFileName(_ target: [String]) {
        Clipboard.copyFileNames(target)
    }

    // MARK: - AppActions

    /// 用指定应用打开选中文件/目录（沙盒门控：先 hasAccess，失败兜底再授权重试）
    func openApp(rid: String, target: [String]) async {
        guard let rcitem = state.getAppItem(rid: rid) else {
            logger.warning("when openapp, but not have app \(rid)")
            return
        }

        let appUrl = rcitem.url
        logger.debug("openApp: rid=\(rid) app=\(appUrl.path) target=\(target) opensNewInstance=\(rcitem.opensNewInstance)")

        // 通过共享目标解析处理「选中文件时打开所在目录」选项
        for resolved in AppPresets.resolveOpenTargets(
            appPath: appUrl.path, explicit: rcitem.opensContainingDir, targetPaths: target
        ) {
            await openWithApp(resolved.url, appUrl: appUrl, opensNewInstance: rcitem.opensNewInstance)
        }
    }

    private func openWithApp(_ url: URL, appUrl: URL, opensNewInstance: Bool) async {
        let logger = self.logger  // 捕获 Sendable logger，供完成回调使用
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        let accessURL = (exists && isDir.boolValue) ? url : url.deletingLastPathComponent()

        // 门控先行：未授权先弹窗，避免"只是打开一个文件"也要用户授权整个父目录的弹窗偏重
        if !permission.hasAccess(to: accessURL) {
            guard await permission.promptForPermission(for: accessURL) != nil else {
                logger.warning("用户取消授权，跳过打开：\(url.path)")
                return
            }
        }

        let config = NSWorkspace.OpenConfiguration()
        // 以新实例打开（浏览器类 app 会新开窗口而非新 tab）
        config.createsNewApplicationInstance = opensNewInstance
        NSWorkspace.shared.open([url], withApplicationAt: appUrl, configuration: config) { [weak self] runningApp, error in
            guard let self else { return }
            if let error {
                // 失败兜底：再弹授权并重试一次
                Task { @MainActor in
                    await self.openRetryAfterPermission(url: url, appUrl: appUrl, accessURL: accessURL, opensNewInstance: opensNewInstance, firstError: error)
                }
            } else if let runningApp {
                logger.debug("Successfully opened with application: \(runningApp.localizedName ?? "Unknown")")
            }
        }
    }

    private func openRetryAfterPermission(url: URL, appUrl: URL, accessURL: URL, opensNewInstance: Bool, firstError: Error) async {
        let logger = self.logger  // 捕获 Sendable logger
        guard await permission.promptForPermission(for: accessURL) != nil else {
            logger.error("打开失败且用户取消授权：\(url.path) — \(firstError.localizedDescription)")
            return
        }
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = opensNewInstance
        NSWorkspace.shared.open([url], withApplicationAt: appUrl, configuration: config) { _, retryError in
            if let retryError {
                logger.error("重试打开仍失败：\(url.path) — \(retryError.localizedDescription)")
            }
        }
    }

    /// 打开常用目录（沙盒门控：目录需已授权，B4 之后添加时即存 bookmark，此处为兜底）
    func openCommonDirs(target: [String]) async {
        logger.debug("开始打开常用目录，目标路径：\(target)")

        for dirPath in target {
            let path = dirPath.removingPercentEncoding ?? dirPath
            let url = URL(fileURLWithPath: path, isDirectory: true)

            if !permission.hasAccess(to: url) {
                guard await permission.promptForPermission(for: url) != nil else {
                    logger.warning("用户取消授权，跳过打开目录：\(path)")
                    continue
                }
            }
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - FileActions

    /// 动作分发入口
    func actionHandler(
        rid: String,
        target: [String],
        trigger: String,
        optionKeyPressed: Bool = false,
        pasteSourcePaths: [String]? = nil,
        pasteWasCut: Bool? = nil
    ) async {
        guard let rcitem = state.getActionItem(rid: rid) else {
            logger.warning("when actionHandler, but not have action \(rid)")
            return
        }

        switch rcitem.id {
        case "copy-path":
            copyPath(target)
        case "copy-file-name":
            copyFileName(target)
        case "cut":
            cutFiles(target, trigger)
        case "paste":
            await pasteFiles(
                target,
                trigger,
                sourcePaths: pasteSourcePaths,
                wasCut: pasteWasCut
            )
        case "move-to":
            await moveToDestination(target, trigger)
        case "delete-direct":
            await deleteFoldorFile(target, trigger, optionKeyPressed: optionKeyPressed)
        case "unhide":
            await unhideFilesAndDirs(target, trigger)
        case "hide":
            await hideFilesAndDirs(target, trigger)
        case "airdrop":
            await showAirDrop(target, trigger)
        default:
            logger.warning("no action id matched")
        }
    }

    /// 「剪切」：把选中项的 file URL 写入剪贴板。可在目标文件夹右键选「粘贴」，
    /// 或到目标目录按 ⌥⌘V（Finder 移动）完成移动。
    func cutFiles(_ target: [String], _ trigger: String) {
        logger.info("---- cutFiles trigger:\(trigger) target:\(target)")
        if trigger == "ctx-container" {
            showAlert(AppLocalization.localized("The current folder cannot be cut. Please select files or subfolders instead."))
            return
        }
        Clipboard.cutFiles(target)
    }

    /// 「粘贴」：把剪贴板中的文件放到目标目录。
    /// - 通过 RClick2「剪切」的项执行移动并清空剪贴板；
    /// - 普通 Finder ⌘C 复制的文件执行复制（不改动源文件与剪贴板）。
    /// 目标目录由扩展在点击时解析并通过 target 传入（当前文件夹或右键的单个文件夹）。
    func pasteFiles(
        _ target: [String],
        _ trigger: String,
        sourcePaths: [String]? = nil,
        wasCut: Bool? = nil,
        pasteboard: NSPasteboard = .general
    ) async {
        logger.info("---- pasteFiles trigger:\(trigger) target:\(target)")
        let fm = FileManager.default

        // 旧版 Finder 扩展（早于 Paste 动作）点击时既不解析目标目录，也不携带
        // 剪贴板内容；此时若继续读剪贴板只会得到误导性的空剪贴板提示。
        guard sourcePaths != nil || wasCut != nil else {
            showAlert(
                AppLocalization.localized("The Finder extension is still an older version. Restart Finder (or turn the RClick2 extension off and on in System Settings) and try again."),
                title: AppLocalization.localized("Restart Finder Extension")
            )
            return
        }

        guard let destinationPath = target.first, !destinationPath.isEmpty else {
            showAlert(AppLocalization.localized("RClick2 cannot access the destination folder."))
            return
        }
        let decodedDestination = destinationPath.removingPercentEncoding ?? destinationPath
        let destinationURL = URL(fileURLWithPath: decodedDestination, isDirectory: true)
        var isDestinationDirectory: ObjCBool = false
        guard fm.fileExists(atPath: destinationURL.path, isDirectory: &isDestinationDirectory),
              isDestinationDirectory.boolValue else {
            showAlert(AppLocalization.localized("RClick2 cannot access the destination folder."))
            return
        }

        var paths = sourcePaths ?? []
        var isCut = wasCut ?? false
        if paths.isEmpty {
            // 扩展未读到内容时，主程序再兜底读一次通用剪贴板。
            let snapshot = Clipboard.filesOnPasteboard(from: pasteboard)
            paths = snapshot.paths
            if snapshot.hasCutMarker { isCut = true }
        }
        guard !paths.isEmpty else {
            showAlert(
                AppLocalization.localized("No files were found on the clipboard to paste."),
                title: AppLocalization.localized("Nothing to Paste"),
                style: .informational
            )
            return
        }

        // 过滤受保护的系统路径与已不存在的源项目（例如粘贴过一次后又点了一次）。
        var candidates = moveCandidates(from: paths)
        candidates.removeAll { !fm.fileExists(atPath: $0.path) }
        guard !candidates.isEmpty else {
            showAlert(
                AppLocalization.localized("The clipboard files no longer exist."),
                title: AppLocalization.localized("Nothing to Paste"),
                style: .informational
            )
            return
        }

        let authorized = await authorizeSourceDirectories(candidates)
        guard !authorized.isEmpty else { return }

        let destinationDir = destinationURL.standardizedFileURL
        if !permission.hasAccess(to: destinationDir) {
            guard await permission.promptForPermission(for: destinationDir) != nil else {
                logger.info("用户取消目标目录授权，取消粘贴")
                return
            }
        }
        guard permission.hasAccess(to: destinationDir) else {
            showAlert(AppLocalization.localized("RClick2 cannot access the destination folder."))
            return
        }

        if isCut {
            if await moveItems(authorized, to: destinationDir) {
                Clipboard.clear(pasteboard)
            }
        } else {
            await copyItems(authorized, to: destinationDir)
        }
    }

    /// 「移动到…」：弹文件夹选择器，把选中项移动到所选目录。
    /// 源目录需要 bookmark 授权，目标目录由 NSOpenPanel 授予并保存 bookmark；
    /// 重名时按 Finder 风格自动追加序号（不覆盖已有文件）。
    func moveToDestination(_ target: [String], _ trigger: String) async {
        logger.info("---- moveToDestination trigger:\(trigger) target:\(target)")
        let fm = FileManager.default

        if trigger == "ctx-container" {
            showAlert(AppLocalization.localized("The current folder cannot be moved. Please select files or subfolders instead."))
            return
        }
        guard !target.isEmpty else { return }

        let candidates = moveCandidates(from: target)
        guard !candidates.isEmpty else { return }

        let authorized = await authorizeSourceDirectories(candidates)
        guard !authorized.isEmpty else { return }

        // 选择目标目录。NSOpenPanel 返回的目录同时携带沙盒授权，
        // 存成 bookmark 后后续移动可直接复用。
        let panel = NSOpenPanel()
        panel.message = AppLocalization.localized("Choose a destination folder for the selected items.")
        panel.prompt = AppLocalization.localized("Move Here")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = authorized.first?.deletingLastPathComponent()
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let destinationURL = panel.url else {
            logger.info("用户取消了移动目标选择")
            return
        }

        var isDestinationDirectory: ObjCBool = false
        guard fm.fileExists(atPath: destinationURL.path, isDirectory: &isDestinationDirectory),
              isDestinationDirectory.boolValue else {
            showAlert(AppLocalization.localized("RClick2 cannot access the destination folder."))
            return
        }

        let destinationDir = destinationURL.standardizedFileURL
        if !permission.hasAccess(to: destinationDir) {
            permission.saveBookmark(for: destinationDir)
        }
        guard permission.hasAccess(to: destinationDir) else {
            showAlert(AppLocalization.localized("RClick2 cannot access the destination folder."))
            return
        }

        await moveItems(authorized, to: destinationDir)
    }

    /// 过滤受保护系统目录并转换成 URL；受保护项会弹窗提示并跳过。
    private func moveCandidates(from paths: [String]) -> [URL] {
        var candidates: [URL] = []
        for item in paths {
            let decodedPath = item.removingPercentEncoding ?? item
            if Utils.isProtectedFolder(decodedPath) {
                showAlert(String(format: AppLocalization.localized("Protected system folders cannot be moved: %@"), decodedPath))
                logger.warning("试图移动受保护的系统文件夹，操作已被阻止：\(decodedPath)")
                continue
            }
            candidates.append(URL(fileURLWithPath: decodedPath))
        }
        return candidates
    }

    /// 源文件所在目录的授权：移动需要改动源目录。用户取消的项跳过。
    private func authorizeSourceDirectories(_ sources: [URL]) async -> [URL] {
        var authorized: [URL] = []
        for source in sources {
            let dirURL = source.deletingLastPathComponent()
            if !permission.hasAccess(to: dirURL) {
                guard await permission.promptForPermission(for: dirURL) != nil else {
                    logger.warning("用户取消授权，跳过移动：\(source.path)")
                    continue
                }
                guard permission.hasAccess(to: dirURL) else {
                    logger.warning("授权未覆盖目标目录，跳过移动：\(source.path)")
                    continue
                }
            }
            authorized.append(source)
        }
        return authorized
    }

    /// 执行移动计划：跳过已在目标目录/移入自身内部的项，冲突自动改名，后台逐项执行。
    /// - Returns: 全部移动成功返回 true；没有可移动项或部分失败返回 false。
    @discardableResult
    private func moveItems(_ sources: [URL], to destinationDir: URL) async -> Bool {
        let fm = FileManager.default

        // 已在目标目录内的项、以及把文件夹移进自身内部的项都跳过。
        let resolvedDestination = destinationDir.resolvingSymlinksInPath()
        let movable = sources.filter { source in
            FileMovePlanner.canMove(source: source.resolvingSymlinksInPath(), to: resolvedDestination)
        }
        guard !movable.isEmpty else {
            showAlert(
                AppLocalization.localized("The selected items are already in that folder, or a folder cannot be moved into itself."),
                title: AppLocalization.localized("Nothing to Move"),
                style: .informational
            )
            return false
        }

        // 先算好每一项的目标位置，重名时按 Finder 风格自动改名（不覆盖已有文件）。
        let plan = movable.map { source -> FileMovePlanner.Item in
            var isDir: ObjCBool = false
            _ = fm.fileExists(atPath: source.path, isDirectory: &isDir)
            let dest = FileMovePlanner.uniqueDestinationURL(
                for: source,
                in: destinationDir,
                isDirectory: isDir.boolValue,
                fileExists: { fm.fileExists(atPath: $0.path) }
            )
            return FileMovePlanner.Item(source: source, destination: dest)
        }

        // 大目录/跨卷复制可能耗时，放到后台执行，避免阻塞主线程。
        let failures = await Task.detached(priority: .userInitiated) {
            FileMoveExecutor.move(plan)
        }.value

        if !failures.isEmpty {
            let detail = failures.prefix(5).map { "\($0.source.lastPathComponent): \($0.reason)" }.joined(separator: "\n")
            logger.error("移动失败 \(failures.count) 项：\(detail)")
            showAlert(String(format: AppLocalization.localized("Could not move some items: %@"), detail))
            return false
        }
        logger.info("已移动 \(plan.count) 项到 \(destinationDir.path)")
        return true
    }

    /// 执行复制计划：允许同目录内复制并自动重名；禁止把文件夹复制进自身内部。
    @discardableResult
    private func copyItems(_ sources: [URL], to destinationDir: URL) async -> Bool {
        let fm = FileManager.default
        let resolvedDestination = destinationDir.resolvingSymlinksInPath()
        let copyable = sources.filter { source in
            !FileMovePlanner.isSameOrDescendant(resolvedDestination, of: source.resolvingSymlinksInPath())
        }
        guard !copyable.isEmpty else {
            showAlert(
                AppLocalization.localized("A folder cannot be copied into itself."),
                title: AppLocalization.localized("Nothing to Paste"),
                style: .informational
            )
            return false
        }

        // 先算好每一项的目标位置，重名时按 Finder 风格自动改名（不覆盖已有文件）。
        let plan = copyable.map { source -> FileMovePlanner.Item in
            var isDir: ObjCBool = false
            _ = fm.fileExists(atPath: source.path, isDirectory: &isDir)
            let dest = FileMovePlanner.uniqueDestinationURL(
                for: source,
                in: destinationDir,
                isDirectory: isDir.boolValue,
                fileExists: { fm.fileExists(atPath: $0.path) }
            )
            return FileMovePlanner.Item(source: source, destination: dest)
        }

        let failures = await Task.detached(priority: .userInitiated) {
            FileCopyExecutor.copy(plan)
        }.value

        if !failures.isEmpty {
            let detail = failures.prefix(5).map { "\($0.source.lastPathComponent): \($0.reason)" }.joined(separator: "\n")
            logger.error("复制失败 \(failures.count) 项：\(detail)")
            showAlert(String(format: AppLocalization.localized("Could not copy some items: %@"), detail))
            return false
        }
        logger.info("已复制 \(plan.count) 项到 \(destinationDir.path)")
        return true
    }

    func showAirDrop(_ target: [String], _ trigger: String) async {
        logger.info("---- showAirDrop trigger:\(trigger)")
        let fm = FileManager.default
        var fileURLs: [URL] = []

        if trigger == "ctx-container" {
            let alert = NSAlert()
            alert.messageText = AppLocalization.localized("Warning")
            alert.informativeText = AppLocalization.localized("The current folder cannot be shared. Please select files or subfolders instead.")
            alert.alertStyle = .warning
            alert.addButton(withTitle: AppLocalization.localized("OK"))
            alert.runModal()
            return
        }

        for item in target {
            let decodedPath = item.removingPercentEncoding ?? item
            logger.info("airdrop path \(decodedPath)")

            if Utils.isProtectedFolder(decodedPath) {
                let alert = NSAlert()
                alert.messageText = AppLocalization.localized("Warning")
                alert.informativeText = String(format: AppLocalization.localized("Protected system folders cannot be shared: %@"), decodedPath)
                alert.alertStyle = .warning
                alert.addButton(withTitle: AppLocalization.localized("OK"))
                alert.runModal()
                logger.warning("试图分享受保护的系统文件夹，操作已被阻止：\(decodedPath)")
                continue
            }

            var isDir: ObjCBool = false
            if fm.fileExists(atPath: decodedPath, isDirectory: &isDir) {
                if isDir.boolValue {
                    logger.warning("不能通过 AirDrop 分享文件夹：\(decodedPath)")
                    let alert = NSAlert()
                    alert.messageText = AppLocalization.localized("Notice")
                    alert.informativeText = String(format: AppLocalization.localized("Folders cannot be shared via AirDrop: %@"), decodedPath)
                    alert.alertStyle = .informational
                    alert.addButton(withTitle: AppLocalization.localized("OK"))
                    alert.runModal()
                    continue
                } else {
                    // 确保有文件所在目录的访问权限
                    let fileURL = URL(fileURLWithPath: decodedPath)
                    let dirURL = fileURL.deletingLastPathComponent()
                    if !permission.hasAccess(to: dirURL) {
                        guard await permission.promptForPermission(for: dirURL) != nil else {
                            logger.warning("用户取消授权，跳过 AirDrop：\(decodedPath)")
                            continue
                        }
                    }
                    fileURLs.append(fileURL)
                }
            }
        }

        if !fileURLs.isEmpty {
            if let airDropService = NSSharingService(named: .sendViaAirDrop) {
                airDropService.perform(withItems: fileURLs)
                logger.info("已通过 AirDrop 分享文件：\(fileURLs.map { $0.path }.joined(separator: ", "))")
            } else {
                logger.warning("无法获取 AirDrop 服务")
            }
        }
    }

    func unhideFilesAndDirs(_ target: [String], _ trigger: String) async {
        logger.info("开始取消隐藏文件和目录，目标路径：\(target)")
        if let dirPath = target.first {
            let fileManager = FileManager.default
            let path = dirPath.removingPercentEncoding ?? dirPath
            logger.info("处理主目录：\(path)")
            let url = URL(fileURLWithPath: path)

            // 确保有目录的访问权限
            if !permission.hasAccess(to: url) {
                guard await permission.promptForPermission(for: url) != nil else {
                    logger.warning("用户取消授权，跳过取消隐藏：\(path)")
                    return
                }
            }

            do {
                let contents = try fileManager.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isHiddenKey], options: [.skipsPackageDescendants])
                for case var fileURL in contents {
                    do {
                        var resourceValues = URLResourceValues()
                        resourceValues.isHidden = false
                        try fileURL.setResourceValues(resourceValues)
                        logger.info("成功取消隐藏：\(fileURL.path)")
                    } catch {
                        logger.error("取消隐藏失败：\(fileURL.path): \(error)")
                    }
                }
            } catch {
                logger.error("获取目录内容失败：\(error)")
            }

            do {
                var resourceValues = URLResourceValues()
                resourceValues.isHidden = false
                var targetURL = url
                try targetURL.setResourceValues(resourceValues)
                logger.info("成功取消隐藏主目录：\(path)")
            } catch {
                logger.error("取消隐藏主目录失败：\(path): \(error)")
            }
            logger.info("取消隐藏操作完成，共处理目录：\(path)")
        }
    }

    func hideFilesAndDirs(_ target: [String], _ trigger: String) async {
        logger.info("开始隐藏文件和目录，目标路径：\(target), 触发器：\(trigger)")
        let fileManager = FileManager.default

        if trigger == "ctx-container", let dirPath = target.first {
            let path = dirPath.removingPercentEncoding ?? dirPath
            logger.info("处理主目录：\(path)")
            let url = URL(fileURLWithPath: path)

            // 确保有目录的访问权限
            if !permission.hasAccess(to: url) {
                guard await permission.promptForPermission(for: url) != nil else {
                    logger.warning("用户取消授权，跳过隐藏：\(path)")
                    return
                }
            }

            do {
                let contents = try fileManager.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsPackageDescendants])
                for case var fileURL in contents {
                    if Utils.isProtectedFolder(fileURL.path) {
                        logger.warning("跳过受保护的文件路径：\(fileURL.path)")
                        continue
                    }
                    do {
                        var resourceValues = URLResourceValues()
                        resourceValues.isHidden = true
                        try fileURL.setResourceValues(resourceValues)
                        logger.info("成功隐藏：\(fileURL.path)")
                    } catch {
                        logger.error("隐藏失败：\(fileURL.path): \(error)")
                    }
                }
            } catch {
                logger.error("获取目录内容失败：\(error)")
            }
        } else if trigger == "ctx-items" {
            for dirPath in target {
                let path = dirPath.removingPercentEncoding ?? dirPath
                logger.info("处理路径：\(path)")
                let url = URL(fileURLWithPath: path)

                if Utils.isProtectedFolder(path) {
                    logger.warning("跳过受保护的文件路径：\(path)")
                    continue
                }

                // 确保有文件所在目录的访问权限
                let dirURL = url.deletingLastPathComponent()
                if !permission.hasAccess(to: dirURL) {
                    guard await permission.promptForPermission(for: dirURL) != nil else {
                        logger.warning("用户取消授权，跳过隐藏：\(path)")
                        continue
                    }
                }

                do {
                    var resourceValues = URLResourceValues()
                    resourceValues.isHidden = true
                    var targetURL = url
                    try targetURL.setResourceValues(resourceValues)
                    logger.info("成功隐藏：\(path)")
                } catch {
                    logger.error("隐藏失败：\(path): \(error)")
                }
            }
        }
        logger.info("隐藏操作完成")
    }

    func deleteFoldorFile(_ target: [String], _ trigger: String, optionKeyPressed: Bool = false) async {
        logger.info("---- deleteFoldorFile trigger:\(trigger) option:\(optionKeyPressed)")
        let fm = FileManager.default

        if trigger == "ctx-container" {
            let alert = NSAlert()
            alert.messageText = AppLocalization.localized("Warning")
            alert.informativeText = AppLocalization.localized("The current folder cannot be deleted. Please select files or subfolders instead.")
            alert.alertStyle = .warning
            alert.addButton(withTitle: AppLocalization.localized("OK"))
            alert.runModal()
            return
        }

        var pathsToDelete: [String] = []
        for item in target {
            let decodedPath = item.removingPercentEncoding ?? item

            if Utils.isProtectedFolder(decodedPath) {
                let alert = NSAlert()
                alert.messageText = AppLocalization.localized("Warning")
                alert.informativeText = String(format: AppLocalization.localized("Protected system folders cannot be deleted: %@"), decodedPath)
                alert.alertStyle = .warning
                alert.addButton(withTitle: AppLocalization.localized("OK"))
                alert.runModal()
                logger.warning("试图删除受保护的系统文件夹，操作已被阻止：\(decodedPath)")
                continue
            }

            pathsToDelete.append(decodedPath)
        }

        guard !pathsToDelete.isEmpty else { return }

        // 先把授权问完，再让确认框当最后一道关卡：确认框里的条目数就是
        // "确认后真的会被删掉的数量"，取消授权的项在确认之前就已经出局。
        // 授权由 BookmarkManager 持有到进程结束，提前检查不会失效。
        var authorized: [String] = []
        for decodedPath in pathsToDelete {
            let dirURL = URL(fileURLWithPath: decodedPath).deletingLastPathComponent()
            if !permission.hasAccess(to: dirURL) {
                guard await permission.promptForPermission(for: dirURL) != nil else {
                    logger.warning("用户取消授权，跳过删除：\(decodedPath)")
                    continue
                }
                guard permission.hasAccess(to: dirURL) else {
                    logger.warning("授权未覆盖目标目录，跳过删除：\(decodedPath)")
                    continue
                }
            }
            authorized.append(decodedPath)
        }

        guard !authorized.isEmpty else { return }

        // 绕过废纸篓的删除默认必须确认；按住 Option 点击是唯一跳过确认的方式。
        if !optionKeyPressed {
            guard confirmation.confirmPermanentDelete(paths: authorized) else {
                logger.info("用户取消了删除确认，共 \(authorized.count) 项未删除")
                return
            }
        }

        for decodedPath in authorized {
            do { try fm.removeItem(atPath: decodedPath) }
            catch { logger.error("delete \(decodedPath) file run error \(error)") }
        }
    }

    // MARK: - NewFileActions

    func createFile(rid: String, target: [String]) async {
        guard let dirPath = targetDirectoryForNewFile(target) else {
            logger.warning("when createFile, but not have target directory")
            return
        }

        let dirURL = URL(fileURLWithPath: dirPath)

        // 确保有目标目录的访问权限
        if !permission.hasAccess(to: dirURL) {
            guard await permission.promptForPermission(for: dirURL) != nil else {
                logger.warning("用户取消授权，跳过创建文件")
                return
            }
        }

        if rid == NewFileMenuItem.customFileId {
            let filePath = getUniqueFilePath(dir: dirPath, ext: "")
            let fileURL = URL(fileURLWithPath: filePath)
            do {
                try Data().write(to: fileURL)
                logger.info("created editable file: \(fileURL.path)")
                revealInFinderAndRename(fileURL)
            } catch {
                logger.error("create editable file error: \(error.localizedDescription)")
            }
            return
        }

        guard let rcitem = state.getFileType(rid: rid) else {
            logger.warning("when createFile, but not have fileType \(rid) ")
            return
        }

        let ext = rcitem.ext
        logger.info("create file dir:\(dirPath) -- ext \(ext)")
        let filePath = getUniqueFilePath(dir: dirPath, ext: ext)
        let fileURL = URL(fileURLWithPath: filePath)

        do {
            let fileManager = FileManager.default

            if let templateUrl = rcitem.template {
                try fileManager.copyItem(at: templateUrl, to: fileURL)
                logger.info("已成功复制模板到目标路径：\(fileURL.path)")
            } else {
                if let defaultTemplateURL = Bundle.main.url(forResource: "template", withExtension: ext.replacingOccurrences(of: ".", with: "")) {
                    logger.info("使用模板创建文件，模板路径：\(defaultTemplateURL.path)")
                    try fileManager.copyItem(at: defaultTemplateURL, to: fileURL)
                    logger.info("已成功复制模板到目标路径：\(fileURL.path)")
                } else {
                    logger.warning("模板文件不存在：\(ext)")
                    try Data().write(to: fileURL)
                }
            }
            revealInFinderAndRename(fileURL)
        } catch let error as NSError {
            switch error.domain {
            case NSCocoaErrorDomain:
                switch error.code {
                case NSFileNoSuchFileError:
                    logger.error("文件不存在：\(filePath)")
                case NSFileWriteOutOfSpaceError:
                    logger.error("磁盘空间不足")
                case NSFileWriteNoPermissionError:
                    logger.error("没有写入权限：\(filePath)")
                default:
                    logger.error("创建文件错误：\(error.localizedDescription) (错误码：\(error.code))")
                }
            default:
                logger.error("未处理的错误：\(error.localizedDescription) (错误码：\(error.code))")
            }
        }
    }

    // MARK: - 辅助

    /// 生成目录内唯一的文件名（避免重名冲突）
    func getUniqueFilePath(dir: String, ext: String) -> String {
        let fileManager = FileManager.default
        let dirURL = URL(fileURLWithPath: dir.hasSuffix("/") ? String(dir.dropLast()) : dir)
        let baseFileName = AppLocalization.localized("Untitled")
        var filePath = dirURL.appendingPathComponent("\(baseFileName)\(ext)").path
        var counter = 1

        while fileManager.fileExists(atPath: filePath) {
            let newFileName = "\(baseFileName)\(counter)"
            filePath = dirURL.appendingPathComponent("\(newFileName)\(ext)").path
            counter += 1
        }

        return filePath
    }

    /// 解析新建文件的目标目录（目录直接用；文件取父目录）
    private func targetDirectoryForNewFile(_ target: [String]) -> String? {
        guard let rawPath = target.first else { return nil }
        let path = rawPath.removingPercentEncoding ?? rawPath
        var isDirectory: ObjCBool = false

        if FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) {
            if isDirectory.boolValue {
                return path
            }
            return URL(fileURLWithPath: path).deletingLastPathComponent().path
        }

        return path
    }

    /// 在 Finder 中选中新文件并触发重命名（需要辅助功能权限）
    private func revealInFinderAndRename(_ fileURL: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([fileURL])

        guard AXIsProcessTrusted() else {
            // 等 Finder 完成激活和选中再弹提示，避免提示窗口被 Finder 抢到后面。
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                self?.presentAccessibilityHintIfNeeded()
            }
            return
        }

        // 权限可用时重新武装一次性提示：用户之后撤销权限，还能再收到一次提醒。
        UserDefaults.group.set(false, forKey: Key.didShowRenamePermissionHint)
        waitForFinderThenRename(fileURL)
    }

    /// 缺少辅助功能权限时只提示一次，之后静默跳过自动重命名。
    private func presentAccessibilityHintIfNeeded() {
        let defaults = UserDefaults.group
        guard !defaults.bool(forKey: Key.didShowRenamePermissionHint) else {
            logger.debug("Accessibility permission still missing; auto-rename skipped")
            return
        }
        defaults.set(true, forKey: Key.didShowRenamePermissionHint)

        let alert = NSAlert()
        alert.messageText = AppLocalization.localized("Auto-Rename Needs Permission")
        alert.informativeText = String(
            format: AppLocalization.localized(
                "RClick2 needs \"%@\" permission to rename a newly created file automatically. Enable it for the RClick2 app in System Settings > %@."
            ),
            SystemSettingsNaming.accessibilitySection,
            SystemSettingsNaming.privacySecuritySection
        )
        alert.alertStyle = .informational
        alert.addButton(withTitle: AppLocalization.localized("Open Settings"))
        alert.addButton(withTitle: AppLocalization.localized("Later"))
        if alert.runModal() == .alertFirstButtonReturn {
            PermissionChecker.openAccessibilitySettings()
        }
    }

    /// 等 Finder 真正成为前台并稳定后再发 Return。
    ///
    /// 原来的固定 0.35s + 0.25s 延时在慢目录或 Finder 响应较慢时会抢跑，
    /// 表现为“有时进入重命名、有时没有”。这里改成轮询前台应用，最多等 2 秒。
    private func waitForFinderThenRename(
        _ fileURL: URL,
        deadline: Date = .now.addingTimeInterval(2),
        activate: Bool = true
    ) {
        if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" {
            // 激活和选中不是同一时刻完成，留一点稳定时间再触发重命名。
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                self?.postReturnKey()
            }
            return
        }

        guard Date() < deadline else {
            logger.warning("Finder did not become active; auto-rename skipped for \(fileURL.path)")
            return
        }

        // 只激活一次，之后单纯轮询，避免每 50ms 重复调用 activate。
        if activate {
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.activate()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.waitForFinderThenRename(fileURL, deadline: deadline, activate: false)
        }
    }

    private func postReturnKey() {
        let keyCodeReturn: CGKeyCode = 36
        let source = CGEventSource(stateID: .hidSystemState)
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCodeReturn, keyDown: true)
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCodeReturn, keyDown: false)
        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }

    /// 新动作的统一提示框；默认是警告样式，可用 title / style 覆盖。
    private func showAlert(_ message: String, title: String? = nil, style: NSAlert.Style = .warning) {
        let alert = NSAlert()
        alert.messageText = title ?? AppLocalization.localized("Warning")
        alert.informativeText = message
        alert.alertStyle = style
        alert.addButton(withTitle: AppLocalization.localized("OK"))
        alert.runModal()
    }
}
