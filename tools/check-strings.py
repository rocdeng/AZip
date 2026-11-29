#!/usr/bin/env python3
"""
AZip 中英文语言包完整性校验脚本 (`tools/check-strings.py`)

检查项：
1. 调用 `plutil -lint` 校验所有 `.strings` 文件语法合法。
2. 检查无重复 key、无空值。
3. 检查 `zh-Hans.lproj` 与 `en.lproj` 对应文件的 key 集合完全一致。
4. 检查每个条目中 key、中文 value、英文 value 的格式化占位符（`%@`、`%d`、`%lld`、`%%` 等）顺序与类型完全一致，换行符 `\\n` 数量一致。
"""

from __future__ import annotations

import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

PAIRS = [
    (
        ROOT / "Resources/zh-Hans.lproj/Localizable.strings",
        ROOT / "Resources/en.lproj/Localizable.strings",
    ),
    (
        ROOT / "Resources/zh-Hans.lproj/ServicesMenu.strings",
        ROOT / "Resources/en.lproj/ServicesMenu.strings",
    ),
]

ENTRY_RE = re.compile(
    r'"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)"\s*;'
)
COMMENT_RE = re.compile(r"/\*.*?\*/|//[^\n]*", re.DOTALL)
FORMAT_RE = re.compile(r"%%|%(\d+\$)?[-+#0 ]*(\d+)?(\.\d+)?(ll|l|h|z|t|j)?[@dDuUxXoOfeEgGcCsSpaAF]")


def unescape_strings(s: str) -> str:
    return (
        s.replace("\\n", "\n")
        .replace("\\t", "\t")
        .replace('\\"', '"')
        .replace("\\\\", "\\")
    )


def parse_strings_file(path: pathlib.Path, errors: list[str]) -> dict[str, str]:
    if not path.exists():
        errors.append(f"缺少语言文件：{path.relative_to(ROOT)}")
        return {}

    proc = subprocess.run(
        ["plutil", "-lint", str(path)],
        capture_output=True,
        text=True,
    )
    if proc.returncode != 0:
        errors.append(f"plutil 语法检查失败 ({path.relative_to(ROOT)}): {proc.stdout.strip()} {proc.stderr.strip()}")

    raw = COMMENT_RE.sub("", path.read_text(encoding="utf-8"))
    entries: dict[str, str] = {}
    for match in ENTRY_RE.finditer(raw):
        key = unescape_strings(match.group(1))
        val = unescape_strings(match.group(2))
        if not val:
            errors.append(f"{path.relative_to(ROOT)}: key {key!r} 的值为空")
        if key in entries:
            errors.append(f"{path.relative_to(ROOT)}: 存在重复 key {key!r}")
        entries[key] = val
    return entries


def extract_specifiers(text: str) -> list[str]:
    return [m.group(0) for m in FORMAT_RE.finditer(text) if m.group(0) != "%%"]


def main() -> int:
    errors: list[str] = []
    total_keys = 0

    for zh_path, en_path in PAIRS:
        zh = parse_strings_file(zh_path, errors)
        en = parse_strings_file(en_path, errors)

        zh_keys = set(zh.keys())
        en_keys = set(en.keys())
        for missing in sorted(zh_keys - en_keys):
            errors.append(f"{en_path.relative_to(ROOT)}: 缺少中文已有的 key {missing!r}")
        for missing in sorted(en_keys - zh_keys):
            errors.append(f"{zh_path.relative_to(ROOT)}: 缺少英文已有的 key {missing!r}")

        for key in zh:
            if key not in en:
                continue
            total_keys += 1
            k_spec = extract_specifiers(key)
            zh_spec = extract_specifiers(zh[key])
            en_spec = extract_specifiers(en[key])
            if k_spec != zh_spec:
                errors.append(
                    f"{zh_path.relative_to(ROOT)}: 占位符不一致 key={k_spec} vs zh={zh_spec} ({key!r})"
                )
            if k_spec != en_spec:
                errors.append(
                    f"{en_path.relative_to(ROOT)}: 占位符不一致 key={k_spec} vs en={en_spec} ({key!r})"
                )
            if key.count("\n") != zh[key].count("\n"):
                errors.append(
                    f"{zh_path.relative_to(ROOT)}: 换行符数量不一致 ({key!r})"
                )
            if key.count("\n") != en[key].count("\n"):
                errors.append(
                    f"{en_path.relative_to(ROOT)}: 换行符数量不一致 ({key!r})"
                )

    if errors:
        print("AZip 语言包校验未通过：", file=sys.stderr)
        for err in errors:
            print(f"  - {err}", file=sys.stderr)
        return 1

    print(f"OK: AZip 中英文语言包共 {total_keys} 组词条，plutil 语法、键值、占位符与换行全部对齐。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
