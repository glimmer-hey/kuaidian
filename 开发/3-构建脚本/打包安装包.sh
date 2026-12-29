#!/bin/bash
# 打包成可分发的 dmg（带窗口背景图与图标位置）
# 用法：./打包安装包.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

if [ ! -d "$ROOT/4-构建产物/快捷一点.app" ]; then
    echo "请先运行 3-构建脚本/构建.sh（在开发目录下）"
    exit 1
fi

# 打包前清掉扩展属性（FinderInfo / fileprovider 等），避免 dmg 内 app 带 detritus（codesign 会拒绝校验）。
xattr -cr "$ROOT/4-构建产物/快捷一点.app" 2>/dev/null || true

# 依赖：Pillow（画背景图）、dmgbuild（写 .DS_Store）
if ! python3 -c "import PIL, dmgbuild" >/dev/null 2>&1; then
    echo "缺少依赖，请先执行："
    echo "  python3 -m pip install --user pillow dmgbuild"
    exit 1
fi

# 背景图里的版本号跟着 Info.plist 走，每次打包重新生成
python3 "$ROOT/3-构建脚本/生成安装包背景图.py"

# 用 dmgbuild 写 .DS_Store：窗口背景图、四个图标位置、隐藏工具栏
# （Finder 自动化被系统权限挡住，这条路不需要 Apple Events）
python3 "$ROOT/3-构建脚本/生成安装包.py"
