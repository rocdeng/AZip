import AppKit
import AZipCore
import SwiftUI

struct InstallTargetSheet: View {
    let entries: [VolumeEntry]
    let onSelect: (VolumeEntry) -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(NSLocalizedString("选择要安装的应用程序", comment: ""))
                .font(AZipFont.windowTitle)

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                        InstallTargetRow(entry: entry) {
                            onSelect(entry)
                        }
                        if index < entries.count - 1 {
                            Divider()
                                .opacity(0.14)
                                .padding(.leading, 54)
                        }
                    }
                }
            }
            .glassInsetCard()
            .frame(height: 240)

            HStack {
                Spacer()
                Button(NSLocalizedString("取消", comment: ""), action: onCancel)
                    .buttonStyle(GlassActionButtonStyle(prominent: false))
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 380)
    }
}

private struct InstallTargetRow: View {
    let entry: VolumeEntry
    let onSelect: () -> Void

    @State private var isHovering = false

    private var displayName: String {
        FileManager.default.displayName(atPath: entry.url.path)
    }

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 10) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: entry.url.path))
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 32, height: 32)
                Text(displayName)
                    .font(AZipFont.body)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: AZipMetrics.selectionCornerRadius, style: .continuous)
                    .fill(Color.accentColor.opacity(isHovering ? 0.16 : 0))
                    .padding(.horizontal, 4)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}
