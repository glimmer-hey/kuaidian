#!/bin/bash
# 双击运行：把「快捷一点」装进应用程序，解除隔离标记，然后启动。
# 若双击时提示“无法验证开发者”：去「系统设置 → 隐私与安全性」点「仍要打开」。
# （macOS 15 起 Apple 移除了“右键 → 打开”的绕过方式）

cd "$(dirname "$0")" || exit 1

SRC="快捷一点.app"
DEST="/Applications/快捷一点.app"

if [ ! -d "$SRC" ]; then
    osascript -e 'display alert "没有找到「快捷一点.app」" message "请把本文件和「快捷一点.app」放在同一个文件夹里，通常是磁盘映像窗口。"'
    exit 1
fi

# 1) 先清掉源文件的隔离标记，复制过去才不会再被拦
xattr -dr com.apple.quarantine "$SRC" 2>/dev/null

# 2) 已安装旧版就先退出并替换
if [ -d "$DEST" ]; then
    CHOICE=$(osascript -e 'button returned of (display alert "「应用程序」里已经有「快捷一点」" message "要替换成这个版本吗？旧版会移到废纸篓。" buttons {"取消", "替换"} default button "替换")' 2>/dev/null)
    if [ "$CHOICE" != "替换" ]; then
        echo "已取消。"
        sleep 1
        exit 0
    fi
    osascript -e 'tell application "Finder" to delete POSIX file "/Applications/快捷一点.app"' >/dev/null 2>&1
    # 还在运行的旧版要先退出，否则删不干净
    pkill -f "/Applications/快捷一点.app/Contents/MacOS/LauncherBar" 2>/dev/null
    sleep 0.5
    rm -rf "$DEST" 2>/dev/null
fi

# 3) 复制安装
if ! cp -R "$SRC" "$DEST" 2>/dev/null; then
    osascript -e 'display alert "安装失败" message "无法写入「应用程序」文件夹。请手动把「快捷一点.app」拖进去。"'
    exit 1
fi

xattr -dr com.apple.quarantine "$DEST" 2>/dev/null

# 3.5) 旧名字的版本还在的话，问一句要不要一起清掉（否则菜单栏会多一个图标）
LEGACY="/Applications/快点.app"
if [ -d "$LEGACY" ]; then
    CHOICE=$(osascript -e 'button returned of (display alert "发现旧版「快点」" message "它在应用程序文件夹里，bundle id 与新版不同，会和新版同时在菜单栏出现。要移到废纸篓吗？" buttons {"保留", "移到废纸篓"} default button "移到废纸篓")' 2>/dev/null)
    if [ "$CHOICE" = "移到废纸篓" ]; then
        pkill -f "$LEGACY/Contents/MacOS/LauncherBar" 2>/dev/null
        osascript -e "tell application \"Finder\" to delete POSIX file \"$LEGACY\"" >/dev/null 2>&1
    fi
fi

# 4) 启动（首次会弹出引导窗口）
open "$DEST"

echo "已安装到「应用程序」并启动。"
echo "接下来在弹出的引导窗口里完成：开启辅助功能 → 重新启动。"
sleep 1

# 5) 提示退出磁盘映像
osascript -e 'display notification "已安装到应用程序文件夹" with title "快捷一点 安装完成"' 2>/dev/null
