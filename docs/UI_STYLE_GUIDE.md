# AZip 界面风格与玻璃材质规范

所有界面开发、视觉调整与新增窗口/弹窗，必须统一遵循本规范，代码单一事实来源为 `Sources/AZipApp/Views/GlassDesignSystem.swift`。

---

## 1. 系统版本分级策略（液态玻璃 vs 自绘毛玻璃）

| 系统版本 | 窗口底层材质 | SwiftUI 控件与浮层 | 边缘切边（Rim Light） |
| --- | --- | --- | --- |
| **macOS 27.0+** | 原生 `NSGlassEffectView`（`style = .regular`） | 原生 `.glassEffect(.regular..., in:)` | 由系统 `NSGlassEffectView` 原生绘制，禁止叠加额外边框 |
| **macOS 14.0–26.x** | `NSVisualEffectView`（`.hudWindow` / `.behindWindow` / `.active` / `alphaValue = 0.99`） | 自绘玻璃样式（深浅色自适应 + 降低透明度兜底） | 无边框浮窗必须叠加 `.glassFloatingRimBorder()` 1pt 渐变高光切边 |

**强制要求**：
- 统一通过 `#available(macOS 27.0, *)` 区分原生液态玻璃与自绘毛玻璃。
- 禁止在业务视图里手写零散的 `NSVisualEffectView` 或 `.ultraThinMaterial` 描边，必须复用 `GlassWindowSurface` 和 `GlassDesignSystem.swift` 提供的样式与修饰器。

---

## 2. 窗口材质与圆角规范（`AZipMetrics`）

- **所有窗口圆角统一为 `14pt`**（`AZipMetrics.windowCornerRadius`，`.continuous` 连续曲率）：
  - 主窗口（DMG 浏览、压缩包浏览、主窗口设置页）：通过 `WindowConfigurator` 调用 `GlassWindowSurface.installWindowBackground(in:)`。
  - 独立设置窗口（`⌘,`）：挂载 `WindowConfigurator(title: "AZip")`，与主窗口设置页保持完全一致。
  - 独立无边框浮窗（解压/安装进度浮窗、密码输入浮窗、悬停预览窗）：统一通过 `GlassWindowSurface.makeFloatingPanelContainer(size:cornerRadius:hostingView:)` 构建，确保 `NSHostingView` 透明无底色。
- **内嵌分组卡片圆角统一为 `12pt`**（`AZipMetrics.cardCornerRadius`）。
- **表单控件/小按钮圆角统一为 `8pt`**（`AZipMetrics.controlCornerRadius`）。

---

## 3. 层次与材质使用原则（避免双层毛玻璃发灰）

1. **玻璃底窗内的分组卡片**（如设置页文件关联列表、`AssociationSheet` 行卡片）：
   - 使用 `.glassInsetCard(cornerRadius:)`。
   - **禁止**在已经是毛玻璃的窗口内部再叠一层 `.ultraThinMaterial`，改用轻通透语义底色 + 1pt 细边框，保持画面通透。
2. **不透明背景上的悬浮容器**（如 DMG 背景图上的未定位文件网格）：
   - 使用 `.glassFloatingCard(cornerRadius:)`（macOS 27+ 原生 `.glassEffect`，低版本自适应毛玻璃 + 细边框 + 柔和阴影）。
3. **顶部轻提示（Banner）**：
   - 使用 `.glassBanner()`。
4. **进度浮窗（解压与安装 App）**：
   - 尺寸统一为 `380 × 88`，图标 `42 × 42`，进度条高度 `6pt` 圆角胶囊。
   - 进度数值使用 `.monospacedDigit()` 防止跳动；任务结束或开启系统「减弱动态效果」时自动停止流光动画。
   - 取消按钮必须带 hover 高亮与圆形点击热区。

---

## 4. 深浅色模式与无障碍适配

- **禁止硬编码单色模式透明值**（例如固定 `Color.black.opacity(0.28)` 或 `.white.opacity(0.90)` 而不区分深浅色）。
- 自绘模式必须同时响应：
  - `@Environment(\.colorScheme)`：深色模式用低饱和白高光 + 偏深阴影；浅色模式用高光顶边 + 微暗底边保证边界清晰。
  - `@Environment(\.accessibilityReduceTransparency)`：开启「降低透明度」时自动退回系统语义实色（`.controlBackgroundColor` / `.windowBackgroundColor` / `.textBackgroundColor`）。
  - `@Environment(\.accessibilityReduceMotion)`：开启「减弱动态效果」时关闭窗口抖动与进度条流光扫过动画。

---

## 5. 玻璃控件交互反馈

- **胶囊按钮**（快速安装、浏览页操作按钮等）：统一使用 `GlassCapsuleButtonStyle(prominent: Bool)`。
  - 主操作按钮（如「快速安装」「解压缩到…」）传 `prominent: true`，通过轻 accent 染色区分主次。
  - 次操作按钮传 `prominent: false`。
  - 低于 macOS 27 的自绘模式必须带 hover 提亮、pressed 轻缩放（`0.97`）与压暗反馈；macOS 27+ 使用原生 `.interactive()`。
- **分段胶囊控件**（前进/后退）：外框使用 `.glassCapsuleGroup()`，内部子按钮带独立 hover 胶囊高亮，中间分隔线随深浅色自适应。
- **弹窗圆角矩形按钮**（如密码浮窗）：使用 `GlassActionButtonStyle(prominent: Bool)`。

---

## 6. 统一字体与字号规范（`AZipFont`）

所有文字必须使用 `AZipFont` 中定义的语义字号，**禁止**在视图中散落硬编码 `.font(.system(size: ...))`（纯 SF Symbols 图标尺寸除外）：

| 语义标识 | 字体规格 | 适用场景 |
| --- | --- | --- |
| `AZipFont.heroTitle` | `22pt Semibold` | 关于页应用名主标题 |
| `AZipFont.windowTitle` | `14pt Semibold` | 弹窗标题、密码框标题、设置页分区标题 |
| `AZipFont.body` | `13pt Regular` | 列表主文案、文件名、常规正文、占位提示 |
| `AZipFont.bodyMedium` | `13pt Medium` | 进度框标题、路径栏、关于页小节标题 |
| `AZipFont.button` | `13pt Medium` | 普通玻璃按钮文字 |
| `AZipFont.buttonProminent` | `13pt Semibold` | 主操作按钮（快速安装、解压缩到…、确认解锁） |
| `AZipFont.subheadline` | `12pt Regular` | 输入框文字、设置选项、弹窗说明正文 |
| `AZipFont.caption` | `11pt Regular` | 进度详情、文件大小/时间、扩展名、错误提示、图标标签、页脚说明 |
| `AZipFont.monoCaption` | `11pt Regular Monospaced` | 悬停文本预览 |
