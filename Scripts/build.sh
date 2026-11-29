#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# 默认构建 Release；需要调试版时：./Scripts/build.sh Debug
CONFIG="${1:-Release}"

# 版本号：每次构建把 patch 位 +1，写回 version.txt 后传给 xcodebuild。
VERSION_FILE="version.txt"
[ -f "$VERSION_FILE" ] || printf '0.1.0\n' > "$VERSION_FILE"

CURRENT="$(tr -d '[:space:]' < "$VERSION_FILE")"
MAJOR="${CURRENT%%.*}"
REST="${CURRENT#*.}"
MINOR="${REST%%.*}"
PATCH="${REST##*.}"
PATCH=$((PATCH + 1))
VERSION="$MAJOR.$MINOR.$PATCH"
printf '%s\n' "$VERSION" > "$VERSION_FILE"

BUILD_NUMBER="$(date +%Y%m%d%H%M)"

# 构建目录不参与 Spotlight 索引，避免系统重新把构建副本注册进「打开方式」。
mkdir -p build
: > build/.metadata_never_index

xcodegen generate
xcodebuild -project AZip.xcodeproj -scheme AZip -configuration "$CONFIG" \
    -derivedDataPath build \
    MARKETING_VERSION="$VERSION" \
    CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
    build -quiet

APP="build/Build/Products/$CONFIG/AZip.app"
DEST="/Applications/AZip.app"

if [ ! -d "$APP" ]; then
    echo "构建产物不存在：$APP" >&2
    exit 1
fi

# 先结束正在运行的旧版本，避免继续用旧二进制。
pkill -f "/Applications/AZip.app/Contents/MacOS/AZip" 2>/dev/null || true

LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister"

# 覆盖安装：在旧版本上直接合并覆盖，不再往废纸篓堆积副本。
if [ -d "$DEST" ]; then
    [ -x "$LSREGISTER" ] && "$LSREGISTER" -u "$DEST" >/dev/null 2>&1 || true
fi

ditto "$APP" "$DEST"

# 所有构建目录都标记为不索引。
for d in build build-*/; do
    if [ -d "$d" ]; then
        : > "$d/.metadata_never_index"
    fi
done

# 只保留 /Applications 的正式版：数据库中其余位置的同名注册项一律注销，
# 否则「打开方式」里会堆出多个 AZip（构建产物、DerivedData、历史遗留副本）。
if [ -x "$LSREGISTER" ]; then
    while IFS= read -r stale; do
        [ -n "$stale" ] || continue
        if [ "$stale" = "$DEST" ]; then
            continue
        fi
        "$LSREGISTER" -u "$stale" >/dev/null 2>&1 || true
    done < <(
        "$LSREGISTER" -dump 2>/dev/null | awk '
            /^path:[ \t]+/ { p=$0; sub(/^path:[ \t]+/, "", p); sub(/ \(0x[0-9a-fA-F]+\)$/, "", p); path=p; next }
            /^identifier:[ \t]+/ { if ($2 == "com.dengpeng.AZip") iszip=1; next }
            /^-{10,}$/ { if (iszip && path != "") print path; path=""; iszip=0; next }
            END { if (iszip && path != "") print path }
        '
    )
    "$LSREGISTER" -f "$DEST" >/dev/null 2>&1 || true
fi

echo "AZip $VERSION ($BUILD_NUMBER, $CONFIG) → $DEST"
