#!/usr/bin/env python3
"""生成 dmg 窗口背景图。

关键约束：Finder 会按「像素 = 点」把背景图画在内容区，锚点是内容区左上角。
窗口大小由 Finder 自己决定（会记住上次的窗口尺寸），所以画布要足够大，
内容固定在左上角，图标位置与这里的坐标一一对应。

产出：
  2-资源文件/安装包背景图.png     1600x1000（1x）
  2-资源文件/安装包背景图@2x.png  3200x2000（2x，dmgbuild 会合并成多分辨率 TIFF）
"""
from PIL import Image, ImageDraw, ImageFont
import os
import subprocess

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
VERSION = subprocess.check_output(
    ["/usr/libexec/PlistBuddy", "-c", "Print :CFBundleShortVersionString",
     os.path.join(ROOT, "2-资源文件", "应用信息.plist")]
).decode().strip()

W, H = 1600, 1000            # 画布（点）
BG = (244, 244, 246)
TITLE = (28, 28, 30)
BODY = (72, 72, 78)
MUTED = (128, 128, 136)
LINE = (214, 214, 220)
ARROW = (168, 174, 184)
FONT = "/System/Library/Fonts/Hiragino Sans GB.ttc"


def render(scale: int, path: str) -> None:
    S = scale
    f = lambda size, bold=False: ImageFont.truetype(
        FONT, int(size * S), index=2 if bold else 0
    )
    img = Image.new("RGB", (W * S, H * S), BG)
    d = ImageDraw.Draw(img)

    def text(x, y, s, size, color, bold=False, anchor="la"):
        d.text((x * S, y * S), s, font=f(size, bold), fill=color, anchor=anchor)

    # 标题（版本号跟着标题实际宽度走，别写死偏移，否则会压在标题下面）
    title = "快捷一点"
    text(46, 30, title, 26, TITLE, bold=True)
    tw = d.textlength(title, font=f(26, True))
    text(46 + tw + 12, 41, f"v{VERSION} · 菜单栏快捷键启动器", 12, MUTED)

    # 主操作说明
    text(46, 78, "把「快捷一点.app」拖进「应用程序」", 15, BODY)

    # 拖拽箭头：两端对应 快捷一点.app(175,160) 和 应用程序(485,160) 图标中心
    y = 160
    d.line([(238 * S, y * S), (405 * S, y * S)], fill=ARROW, width=4 * S)
    d.polygon([(410 * S, y * S), (388 * S, (y - 10) * S), (388 * S, (y + 10) * S)],
              fill=ARROW)
    text(322, 128, "拖到这里", 12, MUTED, anchor="ma")

    # 分隔线
    d.line([(46 * S, 250 * S), (614 * S, 250 * S)], fill=LINE, width=1 * S)

    # 备选方案
    text(46, 266, "不想拖：双击「双击安装.command」，自动装好并启动（推荐）", 13, BODY)
    text(46, 292, "被拦时：系统设置 > 隐私与安全性 > 点「仍要打开」", 12.5, MUTED)

    # 图标行下方的补充说明
    text(46, 438, "装好后在「隐私与安全性 > 辅助功能」勾选「快捷一点」，再重启一次", 12.5, MUTED)

    img.save(path)
    print("saved", path, img.size)


render(1, os.path.join(ROOT, "2-资源文件", "安装包背景图.png"))
render(2, os.path.join(ROOT, "2-资源文件", "安装包背景图@2x.png"))
