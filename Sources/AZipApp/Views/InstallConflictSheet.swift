import SwiftUI

struct InstallConflictSheet: View {
    let appName: String
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(NSLocalizedString("应用程序已存在", comment: ""))
                .font(AZipFont.windowTitle)
            Text(
                String(
                    format: NSLocalizedString("「%@」已在「应用程序」文件夹中。覆盖安装会把旧版本移到废纸篓。", comment: ""),
                    appName
                )
            )
            .font(AZipFont.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Spacer()
                Button(NSLocalizedString("取消", comment: ""), action: onCancel)
                    .buttonStyle(GlassActionButtonStyle(prominent: false))
                    .keyboardShortcut(.cancelAction)
                Button(NSLocalizedString("覆盖安装", comment: ""), action: onConfirm)
                    .buttonStyle(GlassActionButtonStyle(prominent: true))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 380)
    }
}
