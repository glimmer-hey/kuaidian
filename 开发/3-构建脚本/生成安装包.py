#!/usr/bin/env python3
"""用 dmgbuild 打包「快捷一点」：带背景图、四个图标位置、拖拽提示。

dmgbuild 直接写 .DS_Store，不需要 Finder 自动化权限。
用法：python3 build_dmg.py
"""
import os
import subprocess
import sys

import dmgbuild

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
INFO = os.path.join(ROOT, "2-资源文件", "应用信息.plist")
APP = os.path.join(ROOT, "4-构建产物", "快捷一点.app")

version = subprocess.check_output(
    ["/usr/libexec/PlistBuddy", "-c", "Print :CFBundleShortVersionString", INFO]
).decode().strip()

# 每个版本一个文件夹：快捷一点/versions/<版本号>/
RELEASE_DIR = os.path.join(ROOT, "5-发布安装包", version)

if not os.path.isdir(APP):
    sys.exit("请先运行 3-构建脚本/构建.sh（在开发目录下）")

VOLUME = f"快捷一点 {version}"
os.makedirs(RELEASE_DIR, exist_ok=True)
OUT = os.path.join(RELEASE_DIR, f"快捷一点-{version}.dmg")
BG = os.path.join(ROOT, "2-资源文件", "安装包背景图.png")

settings = {
    "filename": OUT,
    "volume_name": VOLUME,
    "format": "UDZO",
    "filesystem": "HFS+",
    "files": [
        APP,
        os.path.join(ROOT, "2-资源文件", "使用说明.txt"),
        os.path.join(ROOT, "2-资源文件", "双击安装.command"),
    ],
    "symlinks": {"应用程序": "/Applications"},
    "background": BG,
    "window_rect": ((240, 160), (900, 630)),
    "icon_size": 96,
    "text_size": 12,
    "icon_locations": {
        "快捷一点.app": (175, 160),
        "应用程序": (485, 160),
        "双击安装.command": (175, 355),
        "使用说明.txt": (485, 355),
    },
    "show_status_bar": False,
    "show_tab_view": False,
    "show_toolbar": False,
    "show_pathbar": False,
    "show_sidebar": False,
    "default_view": "icon-view",
}

if not os.path.exists(BG):
    sys.exit("缺少 2-资源文件/安装包背景图.png，先运行 python3 3-构建脚本/生成安装包背景图.py")

if os.path.exists(OUT):
    os.remove(OUT)

dmgbuild.build_dmg(OUT, VOLUME, settings=settings)
print("打包完成:", OUT)
print("大小:", subprocess.check_output(["du", "-h", OUT]).decode().split()[0])
