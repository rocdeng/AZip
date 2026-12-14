import AppKit
import Foundation
import SwiftUI
import AZipCore

/// 压缩包浏览会话：只解压用户点开/拖出的单个文件，不落地整个包。
@MainActor
final class ArchiveBrowseSession: ObservableObject {
    static let shared = ArchiveBrowseSession()

    @Published private(set) var archiveURL: URL?
    @Published private(set) var entries: [ArchiveEntry] = []
    /// 当前目录的直接子项。提前算好并缓存：大包里每次重绘都过滤排序会明显卡顿。
    @Published private(set) var visibleEntries: [ArchiveEntry] = []
    @Published private(set) var currentPath: String = ""
    @Published private(set) var isLoading = false
    @Published var errorText: String?
    @Published private(set) var isExtractingAll = false

    private var tempDirectory: URL?
    private var cancelFlag = CancelFlag()

    var isActive: Bool { archiveURL != nil }

    var archiveName: String { archiveURL?.lastPathComponent ?? "" }

    var canGoUp: Bool { !currentPath.isEmpty }

    private func recomputeVisibleEntries() {
        visibleEntries = entries
            .filter { $0.parentPath == currentPath }
            .sorted { lhs, rhs in
                if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
    }

    // MARK: - 打开与导航

    func open(_ url: URL) {
        archiveURL = url
        currentPath = ""
        entries = []
        errorText = nil
        isLoading = true

        Task {
            do {
                let list = try await ArchiveReader.list(url)
                guard self.archiveURL == url else { return }
                self.entries = list
                self.isLoading = false
                self.recomputeVisibleEntries()
                self.prefetchCurrentDirectory()
            } catch {
                guard self.archiveURL == url else { return }
                self.isLoading = false
                self.errorText = error.localizedDescription
            }
        }
    }

    func enter(_ entry: ArchiveEntry) {
        guard entry.isDirectory else {
            openEntry(entry)
            return
        }
        currentPath = entry.path.hasSuffix("/")
            ? String(entry.path.dropLast())
            : entry.path
        recomputeVisibleEntries()
        prefetchCurrentDirectory()
    }

    func goUp() {
        guard canGoUp else { return }
        currentPath = (currentPath as NSString).deletingLastPathComponent
        if currentPath == "." { currentPath = "" }
        recomputeVisibleEntries()
        prefetchCurrentDirectory()
    }

    func close() {
        archiveURL = nil
        entries = []
        visibleEntries = []
        currentPath = ""
        errorText = nil
        if let tempDirectory {
            try? FileManager.default.removeItem(at: tempDirectory)
            self.tempDirectory = nil
        }
    }

    // MARK: - 单个条目

    /// 解压单个条目并交给系统打开。
    func openEntry(_ entry: ArchiveEntry) {
        guard let archiveURL else { return }
        Task {
            do {
                let directory = try workingDirectory()
                let extracted = try await ArchiveReader.extract(
                    entry: entry, from: archiveURL, to: directory
                )
                NSWorkspace.shared.open(extracted)
            } catch {
                errorText = error.localizedDescription
            }
        }
    }

    /// 为拖拽准备条目：返回临时目录中的文件 URL（必要时先解压）。
    func prepareForDrag(_ entry: ArchiveEntry) async -> URL? {
        guard let archiveURL else { return nil }
        do {
            let directory = try workingDirectory()
            return try await ArchiveReader.extract(
                entry: entry, from: archiveURL, to: directory
            )
        } catch {
            errorText = error.localizedDescription
            return nil
        }
    }

    /// 进入目录后后台预提取该层内容，供拖拽导出使用。
    /// 目录会连同其全部子项一起提取，保证拖出去的是完整文件夹（空目录也会被创建）。
    func prefetchCurrentDirectory() {
        guard let archiveURL else { return }
        let visible = visibleEntries
        guard !visible.isEmpty else { return }
        let directory: URL
        do { directory = try workingDirectory() } catch { return }

        var paths: [String] = []
        for entry in visible {
            if entry.isDirectory {
                let prefix = entry.path.hasSuffix("/") ? entry.path : entry.path + "/"
                paths.append(entry.path)
                paths.append(contentsOf: entries
                    .filter { $0.path.hasPrefix(prefix) }
                    .map(\.path))
            } else {
                paths.append(entry.path)
            }
        }

        Task.detached(priority: .utility) {
            _ = try? await ProcessRunner.run(
                "/usr/bin/bsdtar",
                ["-xf", archiveURL.path, "-C", directory.path] + paths,
                environment: ["LC_ALL": "C"],
                timeoutSeconds: 300
            )
        }
    }

    /// 拖拽用：返回已提取到临时目录的文件 URL；尚未提取完成时返回 nil。
    func dragURL(for entry: ArchiveEntry) -> URL? {
        guard let tempDirectory else { return nil }
        let url = tempDirectory.appendingPathComponent(entry.path)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private func workingDirectory() throws -> URL {
        if let tempDirectory { return tempDirectory }
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("azip-browse-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        tempDirectory = directory
        return directory
    }

    // MARK: - 全部解压

    /// 解压到 `<parent>/<压缩包名>/`，进度复用通用浮窗。
    func extractAll(to parent: URL) {
        guard let archiveURL, !isExtractingAll else { return }
        let destination = parent.appendingPathComponent(
            (archiveURL.lastPathComponent as NSString).deletingPathExtension
        )
        cancelFlag.reset()
        isExtractingAll = true

        TaskPanelModel.shared.update(
            TaskPanelState(
                kind: .browseExtracting,
                iconURL: archiveURL,
                title: String(
                    format: NSLocalizedString("AZip - 正在解压缩 %@", comment: ""),
                    archiveURL.lastPathComponent
                ),
                detail: NSLocalizedString("准备中…", comment: ""),
                progress: 0,
                isIndeterminate: true
            )
        )
        let mainWindow = NSApp.windows.first {
            $0.identifier?.rawValue == "AZipMainWindow"
        }
        ExtractionWindowController.shared.show(over: mainWindow)

        let flag = cancelFlag
        Task.detached(priority: .userInitiated) { [weak self] in
            do {
                try await ArchiveExtractor.extract(
                    archiveURL: archiveURL,
                    to: destination,
                    progress: { value in
                        DispatchQueue.main.async {
                            guard let self, self.isExtractingAll else { return }
                            TaskPanelModel.shared.update(
                                TaskPanelState(
                                    kind: .browseExtracting,
                                    iconURL: archiveURL,
                                    title: String(
                                        format: NSLocalizedString("AZip - 正在解压缩 %@", comment: ""),
                                        archiveURL.lastPathComponent
                                    ),
                                    detail: String(
                                        format: NSLocalizedString("%d%% · 正在解压", comment: ""),
                                        Int((value * 100).rounded())
                                    ),
                                    progress: value,
                                    isFinished: false,
                                    isIndeterminate: false
                                )
                            )
                        }
                    },
                    isCancelled: { flag.isSet }
                )
                await MainActor.run {
                    self?.finishExtraction(
                        archiveURL: archiveURL,
                        outcome: .succeeded(destination)
                    )
                }
            } catch ArchiveError.cancelled {
                await MainActor.run {
                    self?.finishExtraction(archiveURL: archiveURL, outcome: .cancelled)
                }
            } catch {
                await MainActor.run {
                    self?.finishExtraction(
                        archiveURL: archiveURL,
                        outcome: .failed(error.localizedDescription)
                    )
                }
            }
        }
    }

    private enum BrowseExtractOutcome {
        case succeeded(URL)
        case cancelled
        case failed(String)
    }

    private func finishExtraction(archiveURL: URL, outcome: BrowseExtractOutcome) {
        isExtractingAll = false
        switch outcome {
        case let .succeeded(destination):
            TaskPanelModel.shared.update(
                TaskPanelState(
                    kind: .browseExtracting,
                    iconURL: archiveURL,
                    title: NSLocalizedString("解压完成", comment: ""),
                    detail: String(
                        format: NSLocalizedString("已解压到「%@」", comment: ""),
                        destination.lastPathComponent
                    ),
                    progress: 1,
                    isFinished: true
                )
            )
            NSSound(named: NSSound.Name("Submarine"))?.play()
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(0.8))
                self.dismissExtractionPanel()
                NSWorkspace.shared.activateFileViewerSelecting([destination])
            }
        case .cancelled:
            dismissExtractionPanel()
        case let .failed(message):
            TaskPanelModel.shared.update(
                TaskPanelState(
                    kind: .browseExtracting,
                    iconURL: archiveURL,
                    title: NSLocalizedString("解压失败", comment: ""),
                    detail: message,
                    progress: 0,
                    isFinished: true,
                    isFailed: true
                )
            )
        }
    }

    func cancelExtraction() {
        cancelFlag.set()
    }

    func dismissExtractionPanel() {
        TaskPanelModel.shared.update(nil)
        ExtractionWindowController.shared.close()
        NSApp.windows.first { $0.identifier?.rawValue == "AZipMainWindow" }?
            .makeKeyAndOrderFront(nil)
    }
}
