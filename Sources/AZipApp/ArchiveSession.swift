import AppKit
import OSLog
import Foundation
import SwiftUI
import AZipCore

/// 一次解压任务的可观察状态。
struct ExtractionJob: Identifiable, Sendable {
    enum Phase: Sendable {
        case running
        case finished(URL)
        case failed(String)
        case cancelled
    }

    let id = UUID()
    let sourceURL: URL
    let destination: URL
    var progress: Double = 0
    var phase: Phase = .running
    let startedAt = Date()
}

/// 解压进度回调运行在非隔离上下文，取消标志需要自己保证线程安全。
final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    var isSet: Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func set() {
        lock.lock()
        value = true
        lock.unlock()
    }

    func reset() {
        lock.lock()
        value = false
        lock.unlock()
    }
}

/// 加密压缩包的密码请求。
struct ArchivePasswordRequest: Identifiable {
    let id = UUID()
    let url: URL
    let message: String?
}

@MainActor
final class ArchiveSession: ObservableObject {
    static let shared = ArchiveSession()

    @Published private(set) var job: ExtractionJob?
    /// 需要密码时挂在这里，由密码窗口展示。
    @Published var passwordRequest: ArchivePasswordRequest?
    /// 从拿到文件到真正开始解压之间（含加密检测、等密码）为 true。
    /// 主窗口的「空闲退出」逻辑靠它避免在检测期间把 App 关掉。
    @Published private(set) var isPending = false

    private let cancelFlag = CancelFlag()

    /// 支持自动解压的扩展名（与 Core 的解压器保持一致）。
    nonisolated static var supportedExtensions: Set<String> { ArchiveExtractor.supportedExtensions }

    func extract(url: URL) {
        isPending = true
        // 由文件启动时先把主窗口收起来：检测加密、等密码的这段时间里
        // 主窗口还是个空白页，留在屏幕上会闪一下。
        if DMGSessionModel.shared.launchedWithFile {
            for window in NSApp.windows
            where window.identifier?.rawValue == "AZipMainWindow" {
                window.orderOut(nil)
            }
        }
        // 加密 zip：先要密码。直接解压的话 bsdtar 会去读 stdin，
        // 在 App 里没有终端，进程会永久卡在「准备中」。
        if ArchiveExtractor.isEncrypted(url) {
            passwordRequest = ArchivePasswordRequest(url: url, message: nil)
            // 等 App 完成启动再弹窗：启动事件阶段窗口系统还没准备好，
            // 直接 orderFront 偶尔会被吞掉（表现为没有任何窗口）。
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(180))
                ArchivePasswordWindowController.shared.show()
            }
            return
        }
        startExtraction(url: url, password: nil)
    }

    /// 密码窗口提交后重试解压。
    func submitPassword(_ password: String) {
        guard let request = passwordRequest else { return }
        // 空密码一定解不开（bsdtar 也会直接拒绝），不必启动解压：原地提示错误。
        guard !password.isEmpty else {
            passwordRequest = ArchivePasswordRequest(
                url: request.url,
                message: NSLocalizedString("密码不正确，请重试", comment: "")
            )
            ArchivePasswordWindowController.shared.show()
            return
        }
        isPending = true
        passwordRequest = nil
        ArchivePasswordWindowController.shared.close()
        startExtraction(url: request.url, password: password)
    }

    /// 用户取消输入密码。
    func cancelPasswordPrompt() {
        isPending = false
        passwordRequest = nil
        ArchivePasswordWindowController.shared.close()
        exitIfNoVisibleMainWindow()
    }

    private func startExtraction(url: URL, password: String?) {
        guard job == nil else {
            if !pendingURLs.contains(url) {
                pendingURLs.append(url)
                totalCount += 1
            }
            return
        }
        // 新的一轮会话：重置角标计数。
        if pendingURLs.isEmpty {
            completedCount = 0
            totalCount = 1
        }

        let destination = ArchiveExtractor.defaultDestination(for: url)
        cancelFlag.reset()
        job = ExtractionJob(sourceURL: url, destination: destination)

        updatePanel(
            url: url,
            progress: 0,
            detail: NSLocalizedString("准备中…", comment: ""),
            finished: false,
            indeterminate: true
        )
        startElapsedTimer(url: url)

        // 独立浮窗承载进度，主窗口先让位。
        let mainWindow = NSApp.windows.first {
            $0.identifier?.rawValue == "AZipMainWindow"
        }
        ExtractionWindowController.shared.show(over: mainWindow)

        // 必须脱离主 actor：解压循环里的目录统计是同步 I/O，
        // 跑在 MainActor 上会把界面完全卡死（表现为一直停在「准备中」）。
        let flag = cancelFlag
        Task.detached(priority: .userInitiated) { [weak self] in
            do {
                try await ArchiveExtractor.extract(
                    archiveURL: url,
                    to: destination,
                    password: password,
                    progress: { value in
                        // 用主队列派发而非 Task：解压结束时应用会很快退出，
                        // 悬空的 MainActor Task 可能来不及执行，导致进度不动。
                        DispatchQueue.main.async {
                            guard let self, var current = self.job else { return }
                            // 收到真实进度后停止计时器，避免它每秒把进度条覆盖回不确定样式。
                            self.elapsedTask?.cancel()
                            self.elapsedTask = nil
                            current.progress = value
                            self.job = current
                            self.updatePanel(
                                url: url,
                                progress: value,
                                detail: String(
                                    format: NSLocalizedString("%d%% · 正在解压", comment: ""),
                                    Int((value * 100).rounded())
                                ),
                                finished: false
                            )
                        }
                    },
                    isCancelled: { flag.isSet }
                )

                await MainActor.run {
                    guard let self, var current = self.job else { return }
                    current.progress = 1
                    current.phase = .finished(destination)
                    self.job = current
                    self.elapsedTask?.cancel()
                    self.elapsedTask = nil
                    self.updatePanel(
                        url: url,
                        title: NSLocalizedString("解压完成", comment: ""),
                        progress: 1,
                        detail: String(
                            format: NSLocalizedString("已解压到「%@」", comment: ""),
                            destination.lastPathComponent
                        ),
                        finished: true
                    )
                    NSSound(named: NSSound.Name("Submarine"))?.play()
                    self.advanceOrTerminate(after: 1.2)

                    // 用户显式勾选「解压后删除压缩包」时才动原文件，
                    // 且只移到废纸篓（可恢复），不做不可逆删除。
                    if UserDefaults.standard.bool(forKey: "deleteArchiveAfterExtraction") {
                        var trashed: NSURL?
                        try? FileManager.default.trashItem(
                            at: url,
                            resultingItemURL: &trashed
                        )
                    }
                }
            } catch {
                await MainActor.run {
                    guard let self, var current = self.job else { return }
                    // 计时器会每秒覆盖浮窗文案，失败/取消后必须停掉，
                    // 否则界面看起来像「一直在解压」。
                    self.elapsedTask?.cancel()
                    self.elapsedTask = nil
                    if case ArchiveError.passwordRequired = error {
                        // 密码不对：先弹出密码窗口，再收起进度浮窗。
                        // 顺序不能反：两者之间只要有一瞬间屏幕上没有任何窗口，
                        // AppKit 就会按「最后一个窗口已关闭」直接退出 App。
                        self.passwordRequest = ArchivePasswordRequest(
                            url: url,
                            message: NSLocalizedString("密码不正确，请重试", comment: "")
                        )
                        ArchivePasswordWindowController.shared.show()
                        self.job = nil
                        ExtractionWindowController.shared.close()
                        return
                    }
                    if case ArchiveError.cancelled = error {
                        current.phase = .cancelled
                        self.updatePanel(
                            url: url,
                            title: NSLocalizedString("已取消", comment: ""),
                            progress: current.progress,
                            detail: NSLocalizedString("已停止", comment: ""),
                            finished: true
                        )
                        self.advanceOrTerminate(after: 0.6)
                    } else {
                        current.phase = .failed(error.localizedDescription)
                        self.updatePanel(
                            url: url,
                            title: NSLocalizedString("解压失败", comment: ""),
                            progress: current.progress,
                            detail: error.localizedDescription,
                            finished: true,
                            failed: true
                        )
                    }
                    self.job = current
                }
            }
        }
    }

    private var elapsedTask: Task<Void, Never>?
    /// 已有任务在进行时，新请求排队等待。
    private var pendingURLs: [URL] = []
    /// 本轮会话的进度角标：已完成数 / 总数。
    private var completedCount = 0
    private var totalCount = 0

    /// 解压过程中每秒刷新「已用时间」，配合不确定进度条。
    private func startElapsedTimer(url: URL) {
        elapsedTask?.cancel()
        elapsedTask = Task { @MainActor [weak self] in
            var seconds = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled, self.job != nil else { return }
                seconds += 1
                self.updatePanel(
                    url: url,
                    progress: 0,
                    detail: String(
                        format: NSLocalizedString("正在解压… 已用 %d 秒", comment: ""),
                        seconds
                    ),
                    finished: false,
                    indeterminate: true
                )
            }
        }
    }

    func cancel() {
        cancelFlag.set()
    }

    /// 顶部角标，例如「(1/2)」；只有一个任务时不显示。
    private var badgeSuffix: String {
        guard totalCount > 1 else { return "" }
        return " (\(completedCount + 1)/\(totalCount))"
    }

    /// 明细后缀，提示还有多少在排队。
    private var queueSuffix: String {
        guard !pendingURLs.isEmpty else { return "" }
        return String(
            format: NSLocalizedString(" · 还有 %d 个排队", comment: ""),
            pendingURLs.count
        )
    }

    private func updatePanel(
        url: URL,
        title: String? = nil,
        progress: Double,
        detail: String,
        finished: Bool,
        failed: Bool = false,
        indeterminate: Bool = false
    ) {
        let line = "panel p=\(Int(progress * 100))% \(detail)\n"
        if let h = FileHandle(forWritingAtPath: "/tmp/azip-extract.log") {
            h.seekToEndOfFile(); h.write(Data(line.utf8)); h.closeFile()
        }
        let resolvedTitle = title ?? String(
            format: NSLocalizedString("AZip - 正在解压缩 %@", comment: ""),
            url.lastPathComponent
        )
        TaskPanelModel.shared.update(
            TaskPanelState(
                kind: .extracting,
                iconURL: url,
                title: resolvedTitle + badgeSuffix,
                detail: finished ? detail : detail + queueSuffix,
                progress: progress,
                isFinished: finished,
                isFailed: failed,
                isIndeterminate: indeterminate
            )
        )
    }

    /// 完成/取消后自动关闭浮窗；失败保留，让用户看到原因。
    /// 结束后：若还有排队的压缩包则继续处理，否则关闭浮窗并退出应用。
    private func advanceOrTerminate(after seconds: Double) {
        isPending = false
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            self.elapsedTask?.cancel()
            self.completedCount += 1
            if let next = pendingURLs.first {
                pendingURLs.removeFirst()
                self.job = nil
                self.extract(url: next)
                return
            }
            self.job = nil
            ExtractionWindowController.shared.close()
            exit(0)
        }
    }

    func dismiss() {
        guard let job else { return }
        if case .running = job.phase {
            cancelFlag.set()
            return
        }
        self.job = nil
        ExtractionWindowController.shared.close()
        exitIfNoVisibleMainWindow()
    }

    private func exitIfNoVisibleMainWindow() {
        let hasVisibleMain = NSApp.windows.contains {
            $0.identifier?.rawValue == "AZipMainWindow" && $0.isVisible
        }
        if !hasVisibleMain {
            NSApp.terminate(nil)
        }
    }

    func revealInFinder() {
        guard case let .finished(url) = job?.phase else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
        job = nil
    }
}
