# AZip 开发与本地化规范

## 中英文语言包与「去 AI 化（说人话）」规范（必读，禁止重新全盘搜索语言文件）

### 1. 语言包文件固定位置（直接读取，不要全库搜索）

- **简体中文主文案**：`Resources/zh-Hans.lproj/Localizable.strings`
- **英文主文案**：`Resources/en.lproj/Localizable.strings`
- **简体中文访达服务菜单**：`Resources/zh-Hans.lproj/ServicesMenu.strings`
- **英文访达服务菜单**：`Resources/en.lproj/ServicesMenu.strings`
- **逐条增量台账**：`.humanizer/ledger.json`（由 `.humanizer/mark.py` 维护 `key -> sha256(value)` 指纹）
- **文案完整性校验脚本**：`tools/check-strings.py`

### 2. 去 AI 化（说人话）与增量修改铁律

1. **先查增量，再动手**：每次检查语言包时，先运行 `python3 .humanizer/mark.py pending`，只处理标记为 `NEW` 或 `MODIFIED` 的条目；已记录且未变动的词条不要重复改动。
2. **自然表达原则**：
   - 中文去掉「此…」「该…」「进行…操作」「解压缩」「无法…（生硬官腔）」等翻译腔与开发黑话，统一使用自然口语。
   - 英文遵循 macOS 美式英语习惯（如 `Canceled`、`app`、`Can't` / `Couldn't`），去掉 `Failed to ...`、`Installation in progress`、`default handler` 等生硬表达。
   - **只改等号右侧的译文（value），不改左侧源码键（key）**；严格保持 `%@`、`%d`、`%%` 等占位符顺序和 `\n` 换行符数量一致。
3. **保留单元测试断言**：
   - `Tests/AZipCoreTests/LanguageTests.swift` 断言了以下精确译文，修改时请同步留意：
     - `"文件关联"` (en) == `"File Associations"`
     - `"安装应用"` (en) == `"Install App"`
     - `"DMG 磁盘映像"` (zh-Hans / en) == `"DMG 磁盘映像"` / `"DMG Disk Image"`
     - `"勾选后，双击对应文件将由 AZip 打开。"` (zh-Hans) == `"开启后，在访达里双击对应格式会直接用 AZip 打开。"`
4. **改完必跑校验与台账更新**：
   ```bash
   python3 tools/check-strings.py
   python3 .humanizer/mark.py mark-strings
   python3 .humanizer/mark.py pending
   ```

## 界面风格与玻璃材质规范

- 所有界面、窗口、浮窗与控件开发必须严格遵守 `docs/UI_STYLE_GUIDE.md`。
- 视觉规范的唯一代码实现位于 `Sources/AZipApp/Views/GlassDesignSystem.swift`：
  - **macOS 27.0+** 使用原生液态玻璃（`NSGlassEffectView` / `.glassEffect(...)`）。
  - **低于 macOS 27.0** 使用深浅色自适应且兜底「降低透明度」的自绘毛玻璃。
  - **字体与字号**统一使用 `AZipFont`，**圆角**统一使用 `AZipMetrics`，禁止在业务视图中散落硬编码字号或重复手写玻璃样式。
