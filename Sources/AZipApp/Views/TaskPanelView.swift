import AppKit
import SwiftUI

/// 通用进度浮窗内容：解压与安装共用（380×88 横向条）。
struct TaskPanelView: View {
    let state: TaskPanelState
    let onCancel: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isCancelHovering = false

    var body: some View {
        content
            .frame(width: 380, height: 88)
            .glassFloatingRimBorder()
    }

    private var content: some View {
        HStack(spacing: 12) {
            Image(nsImage: TaskIconCache.icon(for: state.iconURL))
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: 42, height: 42)

            VStack(alignment: .leading, spacing: 6) {
                Text(state.title)
                    .font(AZipFont.bodyMedium)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if state.isIndeterminate && !state.isFinished {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .tint(Color.accentColor)
                        .frame(height: 6)
                } else {
                    ShimmerProgressBar(
                        progress: state.progress,
                        isFinished: state.isFinished
                    )
                }

                Text(state.detail)
                    .font(AZipFont.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if state.showsActionButton {
                Button(action: onCancel) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(
                            isCancelHovering
                                ? Color.primary.opacity(0.90)
                                : Color.secondary.opacity(0.75)
                        )
                        .frame(width: 26, height: 26)
                        .background(
                            Circle().fill(
                                isCancelHovering
                                    ? (colorScheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.07))
                                    : Color.clear
                            )
                        )
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .onHover { isCancelHovering = $0 }
                .animation(.easeOut(duration: 0.14), value: isCancelHovering)
                .help(state.isFailed
                    ? NSLocalizedString("关闭", comment: "")
                    : NSLocalizedString("取消", comment: "")
                )
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}


/// 带流光扫过的进度条：一道高光沿已完成部分循环扫过，裁剪在胶囊内。
///
/// 系统 `ProgressView` / `NSProgressIndicator` 都没有这个样式，只能自己叠。
/// 用 `TimelineView(.animation)` 驱动而不是 `withAnimation(.repeatForever)`：
/// 进度值频繁刷新会让视图重建，前者不会像后者那样反复重启动画。
private struct ShimmerProgressBar: View {
    let progress: Double
    let isFinished: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let bandWidth: CGFloat = 56
    private let period: Double = 1.6

    var body: some View {
        let isDark = colorScheme == .dark
        GeometryReader { geometry in
            let clamped = min(max(progress, 0), 1)
            let filled = max(2, geometry.size.width * clamped)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.10))
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: filled)
                    .overlay {
                        if !isFinished && !reduceMotion {
                            TimelineView(.animation) { context in
                                let phase = context.date
                                    .timeIntervalSinceReferenceDate
                                    .truncatingRemainder(dividingBy: period) / period
                                LinearGradient(
                                    colors: [.clear, .white.opacity(0.60), .clear],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                                .frame(width: bandWidth)
                                .offset(x: (phase - 0.5) * (filled + bandWidth))
                            }
                            // 必须显式撑满填充条：TimelineView 默认只有内容那么大（56pt），
                            // 光带一 offset 就被裁在自己的小盒子里，完全看不见。
                            .frame(width: filled, height: 6)
                            .clipShape(Capsule())
                        }
                    }
            }
        }
        .frame(height: 6)
        .animation(.easeOut(duration: 0.2), value: progress)
    }
}

/// 任务进行中源卷可能被卸载，图标必须在挂载期间取好并缓存。
@MainActor
private enum TaskIconCache {
    private static var cache: [String: NSImage] = [:]

    static func icon(for url: URL) -> NSImage {
        if let cached = cache[url.path] { return cached }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        cache[url.path] = image
        return image
    }
}
