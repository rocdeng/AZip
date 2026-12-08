import AZipCore
import SwiftUI

struct BottomBar: View {
    @ObservedObject var model: DMGSessionModel

    private var isDisabled: Bool {
        model.rootApplications.isEmpty || model.isInstalling
    }

    var body: some View {
        ZStack {
            HStack {
                // 只有磁盘映像里真的存在可进入的文件夹时才需要导航；
                // 普通「应用 + Applications」布局没有层级，按钮默认隐藏。
                if model.hasNavigableFolders {
                    BackForwardControl(
                        canGoBack: model.canGoBack,
                        canGoForward: model.canGoForward,
                        onBack: { model.goBack() },
                        onForward: { model.goForward() }
                    )
                }
                Spacer()
            }

            Button {
                model.requestInstallFromBar()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.yellow)
                    Text(NSLocalizedString("极速安装", comment: ""))
                        .font(AZipFont.buttonProminent)
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 28)
                .padding(.vertical, 11)
            }
            .buttonStyle(GlassCapsuleButtonStyle(prominent: true))
            .disabled(isDisabled)
            .keyboardShortcut("i", modifiers: [.command, .shift])
            .help(NSLocalizedString("把应用安装到「应用程序」文件夹", comment: ""))
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }
}

/// 前进/后退玻璃胶囊：左半后退、右半前进，中间细分隔线。
struct BackForwardControl: View {
    let canGoBack: Bool
    let canGoForward: Bool
    let onBack: () -> Void
    let onForward: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 0) {
            NavItemButton(
                systemName: "chevron.left",
                enabled: canGoBack,
                helpText: NSLocalizedString("后退", comment: ""),
                action: onBack
            )
            Rectangle()
                .fill(colorScheme == .dark ? Color.white.opacity(0.20) : Color.black.opacity(0.12))
                .frame(width: 1, height: 16)
            NavItemButton(
                systemName: "chevron.right",
                enabled: canGoForward,
                helpText: NSLocalizedString("前进", comment: ""),
                action: onForward
            )
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
        .glassCapsuleGroup()
    }
}

private struct NavItemButton: View {
    let systemName: String
    let enabled: Bool
    let helpText: String
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 30, height: 22)
                .background(
                    Capsule().fill(
                        isHovering && enabled
                            ? (colorScheme == .dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08))
                            : Color.clear
                    )
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(enabled ? Color.primary : Color.secondary.opacity(0.35))
        .disabled(!enabled)
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.14), value: isHovering)
        .help(helpText)
    }
}
