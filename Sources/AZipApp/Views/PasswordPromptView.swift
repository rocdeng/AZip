import SwiftUI

/// 加密磁盘映像 / 压缩包的密码输入界面。
struct PasswordPromptView: View {
    let fileName: String
    let message: String?
    /// 标题可区分场景：磁盘映像 / 压缩包。
    var title: String = NSLocalizedString("此磁盘映像已加密", comment: "")
    /// 确认按钮文字：磁盘映像为「解开」，压缩包为「解压」。
    var submitTitle: String = NSLocalizedString("解开", comment: "")
    /// 仅独立无边框浮窗叠加 1pt 高光切边；带标题栏主窗口内不得叠加。
    var showsFloatingRimBorder: Bool = true
    let onSubmit: (String) -> Void
    let onCancel: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var password = ""
    @State private var isRevealed = false
    @FocusState private var isFocused: Bool

    private let fieldShape = RoundedRectangle(
        cornerRadius: AZipMetrics.controlCornerRadius,
        style: .continuous
    )

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "lock.doc")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(.secondary)

            Text(title)
                .font(AZipFont.windowTitle)

            Text(fileName)
                .font(AZipFont.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)

            HStack(spacing: 8) {
                Group {
                    if isRevealed {
                        TextField(NSLocalizedString("密码", comment: ""), text: $password)
                    } else {
                        SecureField(NSLocalizedString("密码", comment: ""), text: $password)
                    }
                }
                .textFieldStyle(.plain)
                .font(AZipFont.subheadline)
                .focused($isFocused)
                .onSubmit(submit)

                Button {
                    isRevealed.toggle()
                } label: {
                    Image(systemName: isRevealed ? "eye.slash" : "eye")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(NSLocalizedString("显示密码", comment: ""))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(fieldShape.fill(fieldBackground))
            .overlay(fieldShape.strokeBorder(fieldBorder, lineWidth: isFocused ? 1.5 : 1))
            .frame(maxWidth: 224)

            if let message {
                Text(message)
                    .font(AZipFont.caption)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 11) {
                Button(NSLocalizedString("取消", comment: ""), action: onCancel)
                    .buttonStyle(GlassActionButtonStyle(prominent: false))
                    .keyboardShortcut(.cancelAction)

                Button(submitTitle, action: submit)
                    .buttonStyle(GlassActionButtonStyle(prominent: true))
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 6)
        }
        .padding(.horizontal, 21)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(OptionalFloatingRimBorder(enabled: showsFloatingRimBorder))
        .onAppear { isFocused = true }
    }

    private var fieldBackground: Color {
        if reduceTransparency {
            return Color(nsColor: .textBackgroundColor)
        }
        return colorScheme == .dark
            ? Color.black.opacity(0.28)
            : Color.white.opacity(0.62)
    }

    private var fieldBorder: Color {
        if isFocused {
            return Color.accentColor.opacity(0.75)
        }
        return colorScheme == .dark
            ? Color.white.opacity(0.16)
            : Color.black.opacity(0.14)
    }

    /// 空密码也允许提交，由上层直接提示密码错误。
    private func submit() {
        onSubmit(password)
        password = ""
    }
}

private struct OptionalFloatingRimBorder: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.glassFloatingRimBorder()
        } else {
            content
        }
    }
}
