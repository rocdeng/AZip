# AZip 中英文语言包去 AI 化（说人话）增量台账

本目录用于按词条粒度记录 AZip 中英文语言包的润色状态，做到**改过的字符串记录下来，下次只改新增或改动项**，无需全库重找语言包。

## 语言包固定路径

- 简体中文主文案：`Resources/zh-Hans.lproj/Localizable.strings`
- 英文主文案：`Resources/en.lproj/Localizable.strings`
- 简体中文访达服务菜单：`Resources/zh-Hans.lproj/ServicesMenu.strings`
- 英文访达服务菜单：`Resources/en.lproj/ServicesMenu.strings`

## 增量工作流命令

```bash
# 1. 查看新增或被修改过的待润色词条
python3 .humanizer/mark.py pending

# 2. 查看总体统计状态
python3 .humanizer/mark.py status

# 3. 校验 plutil 语法、中英文 key 对齐与占位符一致性
python3 tools/check-strings.py

# 4. 润色完成后更新 .humanizer/ledger.json 指纹
python3 .humanizer/mark.py mark-strings
```
