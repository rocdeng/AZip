import AZipCore
import SwiftUI

struct GridContentView: View {
    let entries: [VolumeEntry]
    let onOpen: (VolumeEntry) -> Void
    /// 把 App 拖到「Applications」快捷方式上时直接安装。
    var onInstallDroppedApp: (@MainActor @Sendable (URL) -> Void)? = nil

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 12)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(entries) { entry in
                    FileTile(
                        entry: entry,
                        onDropApp: entry.isApplicationsShortcut ? onInstallDroppedApp : nil,
                        usesOverlayLabel: false
                    ) {
                        onOpen(entry)
                    }
                }
            }
            .padding(20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
