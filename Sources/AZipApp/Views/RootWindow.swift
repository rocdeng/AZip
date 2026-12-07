import AZipCore
import SwiftUI
import UniformTypeIdentifiers

struct RootWindow: View {
    @ObservedObject var model: DMGSessionModel
    @StateObject private var archive = ArchiveSession.shared
    @StateObject private var browse = ArchiveBrowseSession.shared
    @State private var isDropTargeted = false
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        // 毛玻璃由 `WindowConfigurator` 在 AppKit 层铺满整个窗口；
        // 这里不再放任何不透明或材质背景，否则会盖住底层的 behindWindow 模糊。
        Group {
            // 解压进度只由独立浮窗展示，主窗口内不再挂第二份。
            if model.isInstalling {
                // 安装同样只由独立浮窗展示。主窗口可能被点 Dock 图标等方式
                // 重新唤醒，这里保持空白，避免安装栏和提示条露在浮窗后面。
                Color.clear
            } else if browse.isActive {
                BrowseView(session: browse, onClose: {
                    // 直接退出：先关浏览会经过 idle 分支，窗口会闪一下设置界面。
                    browse.close()
                    if model.launchedWithFile { exit(0) }
                })
            } else if isIdle {
                content
            } else {
                // DMG 背景图有固定内在尺寸，会把 VStack 撑高、把安装栏顶出窗口；
                // 这里用 GeometryReader 显式分配：按钮栏固定高度，内容区吃剩余空间。
                GeometryReader { proxy in
                    VStack(spacing: 0) {
                        content
                            .padding(.top, DMGSessionModel.titleBarInset)
                            .frame(height: max(160, proxy.size.height - Self.bottomBarHeight))
                            .clipped()
                        BottomBar(model: model)
                            .frame(height: Self.bottomBarHeight)
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .background(
            WindowConfigurator(
                title: windowTitle,
                hidesWindowChrome: archive.job != nil,
                onWindowReady: { window in
                    // 首帧前为等尺寸而藏起来的窗口：尺寸定下来后再显示。
                    if window.alphaValue == 0, !isArchiveFlow, !isMounting {
                        Self.reveal(window)
                    }
                    let showsSettings = isSettingsPage
                    if !showsSettings { Self.settingsPlacedWindow = nil }
                    if archive.job != nil || model.isInstalling {
                        // 解压/安装由独立浮窗承载，主窗口不露面。
                        window.orderOut(nil)
                    } else if isArchiveFlow {
                        // 检测加密、等密码期间只保持透明，不能 orderOut：
                        // 此时密码窗口还没出来，屏幕上没有任何窗口，
                        // AppKit 会按「最后一个窗口已关闭」直接退出 App。
                        // 密码窗口出现时会自己把主窗口收起来。
                        Self.conceal(window)
                    } else if browse.isActive {
                        Self.resize(window, to: Self.browseSize)
                    } else if showsSettings {
                        Self.placeSettings(window)
                    } else if isIdle {
                        Self.resize(window, to: Self.settingsSize)
                    } else {
                        model.applyPendingWindowSize(to: window)
                    }
                },
                onWindowClose: {
                    // SwiftUI 在打开文件等场景会重建窗口，此时也会收到 willClose。
                    // 延迟一拍再判断：若已有新的可见主窗口，说明只是重建，不能卸载卷。
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(500))
                        let hasVisibleMain = NSApp.windows.contains {
                            $0.identifier?.rawValue == "AZipMainWindow" && $0.isVisible
                        }
                        guard !hasVisibleMain else { return }
                        await model.closeSession()
                    }
                },
                shouldClose: {
                    // 安装期间关窗会中断 ditto 并从源卷卸载，留下暂存残片。
                    guard !model.isInstalling else {
                        model.warnInstallInProgress()
                        return false
                    }
                    return true
                },
                onWindowMove: { window in
                    // 只记忆设置页自己的位置；DMG/浏览窗口的位置不影响下次设置页出现的地方。
                    guard isSettingsPage,
                          Self.settingsPlacedWindow == ObjectIdentifier(window) else { return }
                    WindowFrameMemory.save(window, key: Self.settingsFrameKey)
                },
                onWindowAttach: { window in
                    prepareBeforeFirstFrame(window)
                }
            )
        )
        .frame(
            minWidth: archive.job == nil ? 400 : 360,
            minHeight: archive.job == nil ? 320 : 200
        )
        .background { navigationShortcuts }
        .overlay(alignment: .top) {
            if !model.isInstalling, let banner = model.banner {
                Text(banner.text)
                    .font(.system(size: 11))
                    .foregroundStyle(banner.isError ? Color.red : Color.primary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.top, 52)
                    .onTapGesture { model.banner = nil }
            }
        }
        .onChange(of: archive.job?.id) { _, _ in
            // 解压浮窗用小尺寸，结束后回到设置页尺寸。
            let size = archive.job == nil
                ? Self.settingsSize
                : NSSize(width: 420, height: 240)
            resizeMainWindow(size)
        }
        .onAppear {
            // 注册设置窗口入口；直接启动时由 AppDelegate 触发。
            SettingsWindow.opener = { openSettings() }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers)
        }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.accentColor.opacity(0.7), lineWidth: 2)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.accentColor.opacity(0.08))
                    )
                    .allowsHitTesting(false)
            }
        }
        .sheet(item: $model.pendingApps) { selection in
            InstallTargetSheet(
                entries: selection.entries,
                onSelect: { entry in
                    model.installDirectly(entry)
                },
                onCancel: { model.pendingApps = nil }
            )
            .id(model.language)
            .environment(\.locale, model.language.locale)
        }
        .sheet(item: $model.pendingConflict) { request in
            InstallConflictSheet(
                appName: request.appURL.lastPathComponent,
                onConfirm: {
                    model.confirmConflict()
                },
                onCancel: { model.pendingConflict = nil }
            )
            .id(model.language)
            .environment(\.locale, model.language.locale)
        }
        .sheet(isPresented: $model.showAssociationSheet) {
            AssociationSheet()
                .id(model.language)
                .environment(\.locale, model.language.locale)
        }
    }

    private func resizeMainWindow(_ size: NSSize) {
        guard let window = NSApp.windows.first(
            where: { $0.identifier?.rawValue == "AZipMainWindow" }
        ) ?? NSApp.windows.first(where: { $0.canBecomeMain && !($0 is NSPanel) }) else {
            return
        }
        window.setContentSize(size)
        window.center()
    }

    private static let bottomBarHeight = DMGSessionModel.bottomBarInset
    private static let settingsSize = NSSize(width: 520, height: 600)
    private static let settingsFrameKey = "settingsWindow"
    /// 已按设置页摆放过的窗口；离开设置页时清空，下次回到设置页重新摆放。
    private static var settingsPlacedWindow: ObjectIdentifier?

    /// 进入设置页时只摆放一次：有记忆且仍在屏幕上就回到上次位置，否则沿用原来的居中/保留位置逻辑。
    /// 之后的 `updateNSView` 不再动窗口，避免把用户刚拖到的位置拉回去。
    private static func placeSettings(_ window: NSWindow) {
        let id = ObjectIdentifier(window)
        guard settingsPlacedWindow != id else { return }
        settingsPlacedWindow = id

        let frameSize = window.frameRect(
            forContentRect: NSRect(origin: .zero, size: settingsSize)
        ).size
        if let origin = WindowFrameMemory.savedOrigin(for: settingsFrameKey),
           WindowFrameMemory.isOnVisibleScreen(origin: origin, size: frameSize) {
            window.setFrame(NSRect(origin: origin, size: frameSize), display: true)
        } else {
            resize(window, to: settingsSize)
        }
        ExternalResizeGuard.protect(window)
    }

    /// 只改尺寸、保留用户拖动后的位置；窗口首次出现时才居中。
    private static func resize(_ window: NSWindow, to size: NSSize) {
        if !window.isVisible {
            window.setContentSize(size)
            window.center()
            return
        }
        // setContentSize 会把窗口顶部固定、向下方扩展；保持左下角不动更符合直觉。
        var frame = window.frame
        frame.size = size
        window.setFrame(frame, display: true)
    }

    private var isIdle: Bool {
        if case .idle = model.state { return true }
        return false
    }

    /// 压缩包流程进行中：正在解压，或还在检测加密、等用户输入密码。
    /// 这期间只显示解压浮窗或密码窗口，主窗口不能露面。
    private var isArchiveFlow: Bool {
        archive.job != nil || archive.isPending || archive.passwordRequest != nil
    }

    private var isMounting: Bool {
        if case .mounting = model.state { return true }
        return false
    }

    /// 窗口第一次显示之前同步调用：直接按目标尺寸摆好，或在尺寸未知时先藏起来，
    /// 避免 SwiftUI 默认尺寸的窗口先露一下再变成设置页或 DMG 窗口。
    private func prepareBeforeFirstFrame(_ window: NSWindow) {
        if isArchiveFlow {
            // 解压、等密码只显示独立浮窗；这里先保证主窗口不露面。
            Self.conceal(window)
        } else if isMounting {
            // DMG 的设计尺寸要等挂载、读完 .DS_Store 才知道，期间先藏起来。
            Self.conceal(window)
            // 兜底：挂载太慢时仍要让用户看到进度，不能一直不显示。
            Task { @MainActor [weak window] in
                try? await Task.sleep(for: .seconds(Self.mountRevealDelay))
                guard let window, window.alphaValue == 0, !isArchiveFlow else { return }
                Self.reveal(window)
            }
        } else if browse.isActive {
            Self.resize(window, to: Self.browseSize)
        } else if isSettingsPage {
            Self.placeSettings(window)
        }
    }

    /// 透明藏起窗口，同时不拦截鼠标，避免挡住下面的窗口。
    private static func conceal(_ window: NSWindow) {
        window.alphaValue = 0
        window.ignoresMouseEvents = true
    }

    private static func reveal(_ window: NSWindow) {
        window.alphaValue = 1
        window.ignoresMouseEvents = false
    }

    private static let browseSize = NSSize(width: 680, height: 520)
    /// 挂载超过这个时间仍未得到 DMG 尺寸时，先按当前尺寸显示进度。
    private static let mountRevealDelay: Double = 1.5

    /// 无参数启动时显示的设置页（由文件启动的会话结束后会直接退出，不算设置页）。
    private var isSettingsPage: Bool {
        isIdle && !model.launchedWithFile && archive.job == nil && !browse.isActive
    }

    /// 接收拖入的 `.dmg`：只处理第一个合法磁盘映像。
    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            let url: URL?
            if let data = item as? Data {
                url = URL(dataRepresentation: data, relativeTo: nil)
            } else if let nsURL = item as? NSURL {
                url = nsURL as URL
            } else {
                url = nil
            }
            guard let url else { return }
            let ext = url.pathExtension.lowercased()
            guard DiskImageMounter.isDiskImageFile(url)
                || ArchiveSession.supportedExtensions.contains(ext) else {
                return
            }
            Task { @MainActor in
                if DiskImageMounter.isDiskImageFile(url) {
                    DMGSessionModel.shared.open(dmgURL: url)
                } else {
                    ArchiveSession.shared.extract(url: url)
                }
            }
        }
        return true
    }

    /// 未打开文件时只显示 "AZip"，打开后显示 "AZip - 文件名"。
    private var windowTitle: String {
        if browse.isActive {
            return String(
                format: NSLocalizedString("AZip - 浏览 %@", comment: ""),
                browse.archiveName
            )
        }
        if let job = archive.job {
            return "AZip - \(job.sourceURL.lastPathComponent)"
        }
        switch model.state {
        case .idle, .failed:
            return "AZip"
        default:
            let name = model.dmgName
            return name.isEmpty || name == "AZip" ? "AZip" : "AZip - \(name)"
        }
    }

    /// 导航栏已移除，只保留键盘快捷键（⌘[ / ⌘↑）。
    private var navigationShortcuts: some View {
        VStack(spacing: 0) {
            Button(NSLocalizedString("返回根目录", comment: "")) { model.goBackToRoot() }
                .keyboardShortcut("[", modifiers: .command)
            Button(NSLocalizedString("上一级", comment: "")) { model.goUp() }
                .keyboardShortcut(.upArrow, modifiers: .command)
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle:
            if model.launchedWithFile {
                // 文件会话已结束（取消密码、卸载完成等）：退出，不回落设置。
                // 若存在错误提示，先停留片刻让用户看到，再退出。
                // 解压任务进行中时绝不能退出——压缩包会话不经过 model.state。
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onAppear {
                        let hasBanner = model.banner != nil
                        Task { @MainActor in
                            try? await Task.sleep(
                                for: .seconds(hasBanner ? 2.0 : 0.15)
                            )
                            // 正在解压、检测加密、或等用户输入密码时都不能退出。
                            guard archive.job == nil,
                                  archive.passwordRequest == nil,
                                  !archive.isPending else { return }
                            NSApp.terminate(nil)
                        }
                    }
            } else {
                AssociationSettingsPane()
            }
        case .mounting:
            ProgressView(NSLocalizedString("正在挂载…", comment: ""))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case let .needsPassword(url, message):
            PasswordPromptView(
                fileName: url.lastPathComponent,
                message: message,
                onSubmit: { model.submitPassword($0) },
                onCancel: { model.cancelPasswordPrompt() }
            )
        case let .browsing(entries, layout):
            if let layout, model.navigationStack.isEmpty {
                LayoutContentView(
                    layout: layout,
                    entries: entries,
                    onOpen: model.enter,
                    onInstallDroppedApp: model.installDroppedApp
                )
            } else {
                GridContentView(
                    entries: entries,
                    onOpen: model.enter,
                    onInstallDroppedApp: model.installDroppedApp
                )
            }
        case .installing:
            // 安装进度由独立浮窗展示；主窗口保持空白且会主动隐藏，
            // 这里不再渲染那条临时的大进度条。
            Color.clear
        case .failed(let message):
            placeholder(message)
        }
    }

    private func placeholder(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
