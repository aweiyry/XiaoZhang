# -*- coding: utf-8 -*-
"""生成「小账」App 图标。

设计思路：
  底 = 品牌蓝对角渐变（#4A84B8 → #173E63），左上一点柔光
  中 = 一张白色账页卡（圆角 96），上面三行浅蓝条目 + 一条深蓝合计条
  右上 = 一颗金色四角星（sparkle），压在卡片角上并探出去
账页 → 记账；星 → 双击背面自动识别、AI 补全。
"""
import os
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APPICON = os.path.join(ROOT, "XiaoZhang", "XiaoZhang", "Assets.xcassets", "AppIcon.appiconset")
FLAT = os.path.join(ROOT, "XiaoZhang", "XiaoZhang", "AppIcon")

S = 4                      # 超采样倍数
N = 1024 * S               # 工作画布 4096


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def make_background():
    """对角渐变 + 左上径向柔光，小图算完再放大，省时间。"""
    g = 384
    bg = Image.new("RGB", (g, g))
    px = bg.load()
    c0, c1 = (0x4A, 0x84, 0xB8), (0x17, 0x3E, 0x63)
    for y in range(g):
        for x in range(g):
            t = (x + y) / (2 * (g - 1))
            px[x, y] = lerp(c0, c1, t)

    # 柔光：一张灰度蒙版，模糊后叠加
    glow = Image.new("L", (g, g), 0)
    gd = ImageDraw.Draw(glow)
    cx, cy, r = g * 0.34, g * 0.26, g * 0.62
    gd.ellipse([cx - r, cy - r, cx + r, cy + r], fill=58)
    glow = glow.filter(ImageFilter.GaussianBlur(g * 0.12))
    white = Image.new("RGB", (g, g), (255, 255, 255))
    bg = Image.composite(white, bg, glow.point(lambda v: int(v * 0.42)))

    return bg.resize((N, N), Image.BICUBIC)


def rounded_rect(draw, box, radius, fill):
    draw.rounded_rectangle(box, radius=radius, fill=fill)


def sparkle(draw, cx, cy, outer, inner, fill):
    """四角星（8 点多边形：4 个长尖 + 4 个短尖）。"""
    pts = []
    for i in range(8):
        import math
        ang = math.radians(-90 + i * 45)
        r = outer if i % 2 == 0 else inner
        pts.append((cx + r * math.cos(ang), cy + r * math.sin(ang)))
    draw.polygon(pts, fill=fill)


def render():
    img = make_background().convert("RGB")
    layer = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)

    def u(v):
        return int(round(v * S))

    def box(x0, y0, x1, y1):
        return [u(x0), u(y0), u(x1), u(y1)]

    # ---- 卡片投影：先画一张黑卡，整体模糊后垫底 ----
    shadow = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    sd.rounded_rectangle(
        [u(250), u(220), u(774), u(832)], radius=u(104), fill=(8, 26, 44, 110)
    )
    shadow = shadow.filter(ImageFilter.GaussianBlur(u(24)))
    img = Image.alpha_composite(img.convert("RGBA"), shadow)
    img = img.convert("RGB")

    # ---- 白色账页 ----
    d = ImageDraw.Draw(layer)
    rounded_rect(d, box(250, 200, 774, 812), u(104), (255, 255, 255, 255))

    # 顶部标题条
    rounded_rect(d, box(312, 288, 508, 334), u(23), (0x8F, 0xB1, 0xCF, 0xFF))
    # 三行条目
    rows = [(312, 702), (312, 606), (312, 656)]
    for i, (x0, x1) in enumerate(rows):
        y = 388 + i * 90
        rounded_rect(d, box(x0, y, x1, y + 46), u(23), (0xDC, 0xE7, 0xF1, 0xFF))
    # 底部合计条
    rounded_rect(d, box(312, 682, 712, 746), u(26), (0x35, 0x61, 0x8E, 0xFF))
    # 合计条里的小白条，暗示数字
    rounded_rect(d, box(348, 706, 468, 722), u(8), (255, 255, 255, 0xCC))

    # ---- 金色四角星（压在卡片右上角）----
    glow = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    sparkle(gd, u(788), u(258), u(130), u(32), (255, 196, 77, 90))
    glow = glow.filter(ImageFilter.GaussianBlur(u(28)))
    layer = Image.alpha_composite(layer, glow)

    d = ImageDraw.Draw(layer)
    sparkle(d, u(788), u(258), u(107), u(28), (0xFF, 0xC4, 0x4D, 255))
    # 小星点缀
    sparkle(d, u(886), u(168), u(36), u(9), (0xFF, 0xE0, 0xA6, 255))

    img = Image.alpha_composite(img.convert("RGBA"), layer).convert("RGB")
    # 轻微模糊再缩，权当抗锯齿
    img = img.filter(ImageFilter.GaussianBlur(S * 0.7))
    return img.resize((1024, 1024), Image.LANCZOS)


def main():
    art = render()
    os.makedirs(APPICON, exist_ok=True)
    os.makedirs(FLAT, exist_ok=True)

    master = os.path.join(APPICON, "AppIcon-1024.png")
    art.save(master, "PNG")
    art.save(os.path.join(FLAT, "AppIcon1024.png"), "PNG")

    sizes = {
        "AppIcon20x20@2x.png": 40,
        "AppIcon20x20@3x.png": 60,
        "AppIcon29x29@2x.png": 58,
        "AppIcon29x29@3x.png": 87,
        "AppIcon40x40@2x.png": 80,
        "AppIcon40x40@3x.png": 120,
        "AppIcon60x60@2x.png": 120,
        "AppIcon60x60@3x.png": 180,
        "AppIcon76x76@2x.png": 152,
        "AppIcon83.5x83.5@2x.png": 167,
    }
    for name, size in sizes.items():
        art.resize((size, size), Image.LANCZOS).save(os.path.join(FLAT, name), "PNG")

    print("1024 ->", master)
    print("flat  ->", FLAT, "共", len(sizes) + 1, "个")


if __name__ == "__main__":
    main()
