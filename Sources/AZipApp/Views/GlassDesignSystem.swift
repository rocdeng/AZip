import AppKit
import SwiftUI

// MARK: - Unified Typography

/// 全应用统一字体与字号规范，避免各页面零散硬编码字号。
enum AZipFont {
    /// 关于页主标题
    static let heroTitle: Font = .system(size: 22, weight: .semibold)
    /// 弹窗 / 分区 / 密码页标题
    static let windowTitle: Font = .system(size: 14, weight: .semibold)
    /// 列表项、常规正文
    static let body: Font = .system(size: 13, weight: .regular)
    /// 强调正文、路径栏、进度框标题
    static let bodyMedium: Font = .system(size: 13, weight: .medium)
    /// 普通操作按钮
    static let button: Font = .system(size: 13, weight: .medium)
    /// 主操作按钮（极速安装、确认解锁等）
    static let buttonProminent: Font = .system(size: 13, weight: .semibold)
    /// 输入框、次级说明文字、表单选项
    static let subheadline: Font = .system(size: 12, weight: .regular)
    /// 辅助信息、扩展名、进度详情、错误提示、图标标签
    static let caption: Font = .system(size: 11, weight: .regular)
    /// 文本悬停预览
    static let monoCaption: Font = .system(size: 11, weight: .regular, design: .monospaced)
}

// MARK: - Unified Corner Radii

enum AZipMetrics {
    static let windowCornerRadius: CGFloat = 14
    static let cardCornerRadius: CGFloat = 12
    static let controlCornerRadius: CGFloat = 8
    static let selectionCornerRadius: CGFloat = 6
}

// MARK: - Unified AppKit Window Glass Surface

/// 窗口级玻璃底板工厂：
/// - macOS 27+：使用系统原生 `NSGlassEffectView`（Liquid Glass）。
/// - macOS 14–26：使用 `NSVisualEffectView(.hudWindow, .behindWindow)` 自绘毛玻璃。
@MainActor
enum GlassWindowSurface {
    private static let backgroundViewIdentifier = NSUserInterfaceItemIdentifier(
        "AZipWindowGlassBackground"
    )

    /// 为独立无边框浮窗（解压/安装进度、密码输入、悬停预览）构造根容器。
    static func makeFloatingPanelContainer(
        size: NSSize,
        cornerRadius: CGFloat = AZipMetrics.windowCornerRadius,
        hostingView: NSView
    ) -> NSView {
        let bounds = NSRect(origin: .zero, size: size)
        hostingView.frame = bounds
        hostingView.autoresizingMask = [.width, .height]
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor

        if #available(macOS 27.0, *) {
            let glass = NSGlassEffectView(frame: bounds)
            glass.style = .regular
            glass.cornerRadius = cornerRadius
            glass.contentView = hostingView
            return glass
        }

        let container = NSView(frame: bounds)
        container.wantsLayer = true
        container.layer?.cornerRadius = cornerRadius
        container.layer?.cornerCurve = .continuous
        container.layer?.masksToBounds = true

        let effect = NSVisualEffectView(frame: bounds)
        effect.autoresizingMask = [.width, .height]
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.alphaValue = 0.99
        container.addSubview(effect)
        container.addSubview(hostingView)
        return container
    }

    /// 把唯一一个玻璃背景视图铺在 SwiftUI 宿主视图**之下**（`NSThemeFrame` 中）。
    ///
    /// 关键：玻璃视图不能作为 `contentView`（`NSHostingView`）的子视图添加，
    /// 否则会盖住 SwiftUI 自身绘制的内容。
    static func installWindowBackground(
        in window: NSWindow,
        cornerRadius: CGFloat = AZipMetrics.windowCornerRadius
    ) {
        guard let contentView = window.contentView else { return }

        // 宿主视图不能画不透明底色，否则会挡住底层玻璃材质。
        contentView.wantsLayer = true
        contentView.layer?.backgroundColor = NSColor.clear.cgColor

        let host = contentView.superview ?? contentView
        let frameInHost = contentView.convert(contentView.bounds, to: host)

        if #available(macOS 27.0, *) {
            let glassView: NSGlassEffectView
            if let existing = host.subviews.first(where: {
                $0.identifier == backgroundViewIdentifier
            }) as? NSGlassEffectView {
                glassView = existing
            } else {
                // 清理可能残留的旧背景视图。
                host.subviews
                    .filter { $0.identifier == backgroundViewIdentifier }
                    .forEach { $0.removeFromSuperview() }
                glassView = NSGlassEffectView(frame: frameInHost)
                glassView.identifier = backgroundViewIdentifier
                host.addSubview(glassView, positioned: .below, relativeTo: contentView)
            }
            glassView.frame = frameInHost
            glassView.autoresizingMask = [.width, .height]
            glassView.style = .regular
            glassView.cornerRadius = cornerRadius
            return
        }

        let effectView: NSVisualEffectView
        if let existing = host.subviews.first(where: {
            $0.identifier == backgroundViewIdentifier || $0 is NSVisualEffectView
        }) as? NSVisualEffectView {
            effectView = existing
        } else {
            effectView = NSVisualEffectView(frame: frameInHost)
            host.addSubview(effectView, positioned: .below, relativeTo: contentView)
        }
        effectView.identifier = backgroundViewIdentifier
        effectView.frame = frameInHost
        effectView.autoresizingMask = [.width, .height]
        effectView.material = .hudWindow
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.alphaValue = 0.99
        effectView.wantsLayer = true
        effectView.layer?.cornerRadius = cornerRadius
        effectView.layer?.cornerCurve = .continuous
        effectView.layer?.masksToBounds = true
    }
}

// MARK: - Glass Capsule Button Style

/// 统一的玻璃胶囊按钮样式：
/// - macOS 27+：原生 `.glassEffect(.regular.interactive(), in: Capsule())`
/// - macOS 14–26：适配深浅色与「降低透明度」的自绘毛玻璃，带 hover / pressed 反馈。
struct GlassCapsuleButtonStyle: ButtonStyle {
    var prominent: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        GlassCapsuleButtonBody(
            configuration: configuration,
            prominent: prominent
        )
    }
}

private struct GlassCapsuleButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let prominent: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false

    var body: some View {
        if #available(macOS 27.0, *) {
            nativeBody
        } else {
            customBody
        }
    }

    @available(macOS 27.0, *)
    private var nativeBody: some View {
        configuration.label
            .contentShape(Capsule())
            .glassEffect(
                prominent
                    ? .regular.tint(.accentColor.opacity(0.22)).interactive()
                    : .regular.interactive(),
                in: Capsule()
            )
            .opacity(isEnabled ? 1 : 0.45)
    }

    private var customBody: some View {
        let isDark = colorScheme == .dark
        let hoverBoost: Double = (isHovering && isEnabled) ? 0.08 : 0
        let pressDim: Double = configuration.isPressed ? 0.88 : 1.0

        return configuration.label
            .background(
                Capsule()
                    .fill(baseFill(isDark: isDark))
                    .overlay(
                        Capsule().fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity((isDark ? 0.18 : 0.55) + hoverBoost),
                                    Color.white.opacity((isDark ? 0.03 : 0.14) + hoverBoost * 0.4)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    )
                    .overlay {
                        if prominent {
                            Capsule()
                                .fill(Color.accentColor.opacity(isDark ? 0.16 : 0.11))
                        }
                    }
            )
            .overlay(
                Capsule().strokeBorder(
                    LinearGradient(
                        colors: borderColors(isDark: isDark),
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
            )
            .shadow(
                color: Color.black.opacity(isDark ? (prominent ? 0.28 : 0.20) : (prominent ? 0.12 : 0.08)),
                radius: prominent ? 8 : 6,
                y: 2
            )
            .scaleEffect(configuration.isPressed && isEnabled ? 0.97 : 1.0)
            .opacity((isEnabled ? 1.0 : 0.45) * pressDim)
            .contentShape(Capsule())
            .onHover { isHovering = $0 }
            .animation(.easeOut(duration: 0.14), value: isHovering)
            .animation(.easeOut(duration: 0.10), value: configuration.isPressed)
    }

    private func baseFill(isDark: Bool) -> AnyShapeStyle {
        if reduceTransparency {
            return AnyShapeStyle(
                isDark
                    ? Color(nsColor: .controlBackgroundColor)
                    : Color(nsColor: .windowBackgroundColor)
            )
        }
        return AnyShapeStyle(.ultraThinMaterial)
    }

    private func borderColors(isDark: Bool) -> [Color] {
        if isDark {
            return [
                Color.white.opacity(prominent ? 0.50 : 0.42),
                Color.white.opacity(0.12)
            ]
        }
        return [
            Color.white.opacity(0.85),
            Color.black.opacity(prominent ? 0.16 : 0.11)
        ]
    }
}

// MARK: - Glass Action Button Style (Rounded Rect, e.g. Password Panel)

/// 圆角矩形玻璃按钮（用于密码浮窗的取消/确认按钮）：
/// 完整适配深浅色模式、hover/pressed 反馈及 macOS 27 原生液态玻璃。
struct GlassActionButtonStyle: ButtonStyle {
    var prominent: Bool

    func makeBody(configuration: Configuration) -> some View {
        GlassActionButtonBody(
            configuration: configuration,
            prominent: prominent
        )
    }
}

private struct GlassActionButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let prominent: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false

    private let shape = RoundedRectangle(
        cornerRadius: AZipMetrics.controlCornerRadius,
        style: .continuous
    )

    var body: some View {
        if #available(macOS 27.0, *) {
            nativeBody
        } else {
            customBody
        }
    }

    @available(macOS 27.0, *)
    private var nativeBody: some View {
        configuration.label
            .font(prominent ? AZipFont.buttonProminent : AZipFont.button)
            .foregroundStyle(prominent ? Color.white : Color.primary)
            .padding(.horizontal, 22)
            .padding(.vertical, 7)
            .contentShape(shape)
            .glassEffect(
                prominent
                    ? .regular.tint(.accentColor).interactive()
                    : .regular.interactive(),
                in: shape
            )
            .opacity(isEnabled ? 1 : 0.45)
    }

    private var customBody: some View {
        let isDark = colorScheme == .dark

        return configuration.label
            .font(prominent ? AZipFont.buttonProminent : AZipFont.button)
            .foregroundStyle(prominent ? Color.white : Color.primary)
            .padding(.horizontal, 22)
            .padding(.vertical, 7)
            .background(
                shape.fill(backgroundColor(isDark: isDark))
            )
            .overlay(
                shape.strokeBorder(borderColor(isDark: isDark), lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed && isEnabled ? 0.97 : 1.0)
            .opacity(configuration.isPressed ? 0.85 : (isEnabled ? 1.0 : 0.45))
            .contentShape(shape)
            .onHover { isHovering = $0 }
            .animation(.easeOut(duration: 0.14), value: isHovering)
            .animation(.easeOut(duration: 0.10), value: configuration.isPressed)
    }

    private func backgroundColor(isDark: Bool) -> Color {
        if prominent {
            let base = Color.accentColor
            return isHovering ? base.opacity(0.92) : base.opacity(reduceTransparency ? 1.0 : 0.88)
        }
        if reduceTransparency {
            return Color(nsColor: .controlBackgroundColor)
        }
        if isDark {
            return Color.white.opacity(isHovering ? 0.18 : 0.11)
        }
        return Color.black.opacity(isHovering ? 0.10 : 0.06)
    }

    private func borderColor(isDark: Bool) -> Color {
        if prominent {
            return Color.white.opacity(isDark ? 0.26 : 0.30)
        }
        return isDark ? Color.white.opacity(0.18) : Color.black.opacity(0.10)
    }
}

// MARK: - Glass Surface Modifiers

/// 分段玻璃胶囊容器（如前进/后退导航控件）。
private struct GlassCapsuleGroupModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if #available(macOS 27.0, *) {
            content
                .glassEffect(.regular.interactive(), in: Capsule())
        } else {
            let isDark = colorScheme == .dark
            content
                .background(
                    Capsule()
                        .fill(
                            reduceTransparency
                                ? AnyShapeStyle(Color(nsColor: .controlBackgroundColor))
                                : AnyShapeStyle(.ultraThinMaterial)
                        )
                        .overlay(
                            Capsule().fill(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(isDark ? 0.16 : 0.50),
                                        Color.white.opacity(isDark ? 0.03 : 0.12)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                        )
                )
                .overlay(
                    Capsule().strokeBorder(
                        LinearGradient(
                            colors: isDark
                                ? [Color.white.opacity(0.40), Color.white.opacity(0.12)]
                                : [Color.white.opacity(0.85), Color.black.opacity(0.11)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
                )
                .shadow(
                    color: Color.black.opacity(isDark ? 0.20 : 0.08),
                    radius: 6,
                    y: 2
                )
        }
    }
}

/// 嵌在玻璃窗口内部的内容分组卡片：
/// 不再叠第二层 `.ultraThinMaterial`，改用轻通透语义底色 + 细边框，避免双层毛玻璃发灰。
private struct GlassInsetCardModifier: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let isDark = colorScheme == .dark
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let fillColor: Color = if reduceTransparency {
            Color(nsColor: .controlBackgroundColor)
        } else if isDark {
            Color.white.opacity(0.06)
        } else {
            Color.white.opacity(0.52)
        }
        let strokeColor: Color = isDark
            ? Color.white.opacity(0.13)
            : Color.black.opacity(0.08)

        content
            .background(shape.fill(fillColor))
            .overlay(shape.strokeBorder(strokeColor, lineWidth: 1))
    }
}

/// 独立悬浮卡片（如 DMG 背景图上未定位文件的容器）：
/// macOS 27+ 使用原生液态玻璃，低版本使用适配深浅色的毛玻璃卡片。
private struct GlassFloatingCardModifier: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(macOS 27.0, *) {
            content
                .glassEffect(.regular, in: shape)
        } else {
            let isDark = colorScheme == .dark
            content
                .background(
                    shape.fill(
                        reduceTransparency
                            ? AnyShapeStyle(Color(nsColor: .windowBackgroundColor))
                            : AnyShapeStyle(.ultraThinMaterial)
                    )
                )
                .overlay(
                    shape.strokeBorder(
                        isDark ? Color.white.opacity(0.22) : Color.black.opacity(0.10),
                        lineWidth: 1
                    )
                )
                .shadow(
                    color: Color.black.opacity(isDark ? 0.24 : 0.10),
                    radius: 10,
                    y: 3
                )
        }
    }
}

/// 顶部轻提示胶囊（Banner）。
private struct GlassBannerModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if #available(macOS 27.0, *) {
            content
                .glassEffect(.regular, in: Capsule())
        } else {
            let isDark = colorScheme == .dark
            content
                .background(
                    Capsule()
                        .fill(
                            reduceTransparency
                                ? AnyShapeStyle(Color(nsColor: .windowBackgroundColor))
                                : AnyShapeStyle(.regularMaterial)
                        )
                )
                .overlay(
                    Capsule().strokeBorder(
                        isDark ? Color.white.opacity(0.22) : Color.black.opacity(0.10),
                        lineWidth: 1
                    )
                )
                .shadow(
                    color: Color.black.opacity(isDark ? 0.25 : 0.10),
                    radius: 8,
                    y: 2
                )
        }
    }
}

/// 无边框浮窗 1pt 玻璃切边（Rim Light）：
/// - macOS 27+ 由 `NSGlassEffectView` 原生绘制边缘高光，此处不再重复叠边；
/// - macOS 14–26 补齐顶部亮、底部柔和的 1pt 轮廓，避免浮窗融进深/浅壁纸。
private struct GlassFloatingRimBorderModifier: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        if #available(macOS 27.0, *) {
            content
        } else {
            let isDark = colorScheme == .dark
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            content
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: isDark
                                ? [Color.white.opacity(0.32), Color.white.opacity(0.10)]
                                : [Color.white.opacity(0.82), Color.black.opacity(0.12)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
                    .allowsHitTesting(false)
                )
        }
    }
}

extension View {
    func glassCapsuleGroup() -> some View {
        modifier(GlassCapsuleGroupModifier())
    }

    func glassInsetCard(cornerRadius: CGFloat = AZipMetrics.cardCornerRadius) -> some View {
        modifier(GlassInsetCardModifier(cornerRadius: cornerRadius))
    }

    func glassFloatingCard(cornerRadius: CGFloat = AZipMetrics.windowCornerRadius) -> some View {
        modifier(GlassFloatingCardModifier(cornerRadius: cornerRadius))
    }

    func glassBanner() -> some View {
        modifier(GlassBannerModifier())
    }

    func glassFloatingRimBorder(cornerRadius: CGFloat = AZipMetrics.windowCornerRadius) -> some View {
        modifier(GlassFloatingRimBorderModifier(cornerRadius: cornerRadius))
    }
}
