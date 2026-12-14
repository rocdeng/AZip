import Foundation

/// 独立进度浮窗展示的任务：解压与安装共用同一套外观。
struct TaskPanelState: Identifiable, Sendable {
    enum Kind: Sendable {
        case extracting
        case browseExtracting
        case installing
    }

    let id = UUID()
    let kind: Kind
    let iconURL: URL
    let title: String
    let detail: String
    var progress: Double
    var isFinished: Bool = false
    /// 任务失败：保留浮窗让用户看到原因，同时把操作按钮切换为「关闭」。
    var isFailed: Bool = false
    /// 无法精确计算进度时使用不确定动画。
    var isIndeterminate: Bool = false
    /// 进行中允许取消，失败后允许关闭；正常完成后隐藏按钮。
    var showsActionButton: Bool { !isFinished || isFailed }
}

@MainActor
final class TaskPanelModel: ObservableObject {
    static let shared = TaskPanelModel()

    @Published private(set) var state: TaskPanelState?

    func update(_ state: TaskPanelState?) {
        self.state = state
    }
}
