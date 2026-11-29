#!/usr/bin/env python3
"""
AZip 语言包去 AI 化（说人话）逐条增量台账工具 (`.humanizer/mark.py`)

追踪范围：
  - `Resources/zh-Hans.lproj/Localizable.strings`
  - `Resources/en.lproj/Localizable.strings`
  - `Resources/zh-Hans.lproj/ServicesMenu.strings`
  - `Resources/en.lproj/ServicesMenu.strings`

子命令：
  - `status`       汇总各语言包总条数、已处理条数、新增/改动待处理条数
  - `pending`      逐条列出新增或译文改动过的待处理条目（下次默认只检查这些）
  - `mark-strings` 将当前（或指定语言包）全部条目的译文指纹记录为「已去 AI 化」
"""

from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
LEDGER_PATH = pathlib.Path(__file__).resolve().parent / "ledger.json"

LANGUAGE_FILES = [
    pathlib.Path("Resources/zh-Hans.lproj/Localizable.strings"),
    pathlib.Path("Resources/en.lproj/Localizable.strings"),
    pathlib.Path("Resources/zh-Hans.lproj/ServicesMenu.strings"),
    pathlib.Path("Resources/en.lproj/ServicesMenu.strings"),
]

ENTRY_RE = re.compile(r'"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)"\s*;')
COMMENT_RE = re.compile(r"/\*.*?\*/|//[^\n]*", re.DOTALL)


def sha256_text(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def unescape_strings(s: str) -> str:
    return (
        s.replace("\\n", "\n")
        .replace("\\t", "\t")
        .replace('\\"', '"')
        .replace("\\\\", "\\")
    )


def parse_strings(rel_path: pathlib.Path) -> dict[str, str]:
    full = ROOT / rel_path
    if not full.exists():
        return {}
    raw = COMMENT_RE.sub("", full.read_text(encoding="utf-8"))
    entries: dict[str, str] = {}
    for match in ENTRY_RE.finditer(raw):
        entries[unescape_strings(match.group(1))] = unescape_strings(match.group(2))
    return entries


def load_ledger() -> dict:
    if not LEDGER_PATH.exists():
        return {"version": 2, "files": {}, "strings": {}}
    try:
        data = json.loads(LEDGER_PATH.read_text(encoding="utf-8"))
        data.setdefault("version", 2)
        data.setdefault("files", {})
        data.setdefault("strings", {})
        return data
    except Exception:
        return {"version": 2, "files": {}, "strings": {}}


def save_ledger(data: dict) -> None:
    LEDGER_PATH.write_text(
        json.dumps(data, ensure_ascii=False, indent=2, sort_keys=True) + "\n",
        encoding="utf-8",
    )


def compute_diff(rel_path: pathlib.Path, ledger: dict) -> tuple[dict[str, str], list[tuple[str, str, str]]]:
    current = parse_strings(rel_path)
    recorded: dict[str, dict] = ledger.get("strings", {}).get(rel_path.as_posix(), {})
    pending: list[tuple[str, str, str]] = []
    for k, v in current.items():
        digest = sha256_text(v)
        prev = recorded.get(k)
        if prev is None:
            pending.append(("NEW", k, v))
        elif prev.get("sha256") != digest:
            pending.append(("MODIFIED", k, v))
    return current, pending


def cmd_status(_args: argparse.Namespace) -> int:
    ledger = load_ledger()
    total_all = 0
    pending_all = 0
    for rel in LANGUAGE_FILES:
        current, pending = compute_diff(rel, ledger)
        total = len(current)
        pend = len(pending)
        done = total - pend
        total_all += total
        pending_all += pend
        print(f"{rel.as_posix()}: 共 {total} 条 | 已记录 {done} 条 | 待处理 {pend} 条")
    print(f"合计：共 {total_all} 条，待处理 {pending_all} 条。")
    return 0


def cmd_pending(_args: argparse.Namespace) -> int:
    ledger = load_ledger()
    any_pending = False
    for rel in LANGUAGE_FILES:
        _, pending = compute_diff(rel, ledger)
        if not pending:
            continue
        any_pending = True
        print(f"=== {rel.as_posix()} ({len(pending)} 条待处理) ===")
        for status, k, v in pending:
            print(f"  [{status}] {k}  =>  {v}")
    if not any_pending:
        print("没有待处理的新增或改动词条（全部中英文语言包均已去 AI 化并记录）。")
    return 0


def cmd_mark_strings(args: argparse.Namespace) -> int:
    ledger = load_ledger()
    now = dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")
    targets = [pathlib.Path(p) for p in args.paths] if args.paths else LANGUAGE_FILES
    for rel in targets:
        full = ROOT / rel
        if not full.exists():
            print(f"跳过不存在的文件：{rel}", file=sys.stderr)
            continue
        current = parse_strings(rel)
        prev_map: dict[str, dict] = ledger["strings"].get(rel.as_posix(), {})
        new_map: dict[str, dict] = {}
        updated_count = 0
        for k, v in current.items():
            digest = sha256_text(v)
            old = prev_map.get(k)
            if old and old.get("sha256") == digest:
                new_map[k] = old
            else:
                new_map[k] = {
                    "sha256": digest,
                    "value": v,
                    "updated_at": now,
                }
                updated_count += 1
        ledger["strings"][rel.as_posix()] = new_map
        ledger["files"][rel.as_posix()] = {
            "sha256": hashlib.sha256(full.read_bytes()).hexdigest(),
            "total_strings": len(current),
            "updated_at": now,
        }
        print(f"已记录 {rel.as_posix()}：共 {len(current)} 条（本次更新 {updated_count} 条）")
    save_ledger(ledger)
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="AZip 语言包去 AI 化逐条增量台账工具")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_status = sub.add_parser("status", help="查看语言包处理进度")
    p_status.set_defaults(func=cmd_status)

    p_pending = sub.add_parser("pending", help="列出新增或改动过的待润色词条")
    p_pending.set_defaults(func=cmd_pending)

    p_mark = sub.add_parser("mark-strings", help="将已润色的词条记录到 ledger.json")
    p_mark.add_argument("paths", nargs="*", help="指定语言包路径（默认全部）")
    p_mark.set_defaults(func=cmd_mark_strings)

    args = parser.parse_args()
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
