#!/usr/bin/env python3
"""Generate the RClick2 DMG window background (1x and 2x).

Usage:
    python3 scripts/generate-dmg-background.py

Produces:
    images/dmg/background.png      (660 x 450)
    images/dmg/background@2x.png   (1320 x 900)
"""

from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "images" / "dmg"
ICON_PATH = ROOT / "RClick" / "Assets.xcassets" / "AppIcon.appiconset" / "AppIcon@4x.png"

W, H = 660, 450
S = 2  # render at 2x, downsample for the 1x asset


def sc(value: float) -> int:
    return int(round(value * S))


def load_font(candidates: list[str], size: float) -> ImageFont.FreeTypeFont:
    for candidate in candidates:
        path = Path(candidate)
        if path.exists():
            try:
                return ImageFont.truetype(str(path), sc(size))
            except OSError:
                continue
    # Last-resort default; layout still works, just with a generic face.
    return ImageFont.load_default(size=sc(size))


# Font candidates cover Windows and macOS.
CN_REGULAR = [
    "C:/Windows/Fonts/msyh.ttc",
    "C:/Windows/Fonts/simhei.ttf",
    "/System/Library/Fonts/PingFang.ttc",
    "/System/Library/Fonts/Hiragino Sans GB.ttc",
    "/Library/Fonts/Arial Unicode.ttf",
]
CN_BOLD = [
    "C:/Windows/Fonts/msyhbd.ttc",
    "C:/Windows/Fonts/msyh.ttc",
    "/System/Library/Fonts/PingFang.ttc",
    "/System/Library/Fonts/Hiragino Sans GB.ttc",
    "/Library/Fonts/Arial Unicode.ttf",
]
EN_REGULAR = [
    "C:/Windows/Fonts/segoeui.ttf",
    "C:/Windows/Fonts/arial.ttf",
    "/System/Library/Fonts/Helvetica.ttc",
    "/System/Library/Fonts/SFNS.ttf",
]
EN_BOLD = [
    "C:/Windows/Fonts/segoeuib.ttf",
    "C:/Windows/Fonts/arialbd.ttf",
    "/System/Library/Fonts/Helvetica.ttc",
    "/System/Library/Fonts/SFNS.ttf",
]
MONO = [
    "C:/Windows/Fonts/consola.ttf",
    "C:/Windows/Fonts/cour.ttf",
    "/System/Library/Fonts/Menlo.ttc",
    "/System/Library/Fonts/Monaco.ttf",
]


def gradient_background() -> Image.Image:
    top = (248, 250, 255)
    bottom = (231, 240, 252)
    image = Image.new("RGB", (sc(W), sc(H)), top)
    draw = ImageDraw.Draw(image)
    for y in range(sc(H)):
        t = y / max(1, sc(H) - 1)
        color = tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3))
        draw.line([(0, y), (sc(W), y)], fill=color)

    # Soft decorative blobs for depth.
    overlay = Image.new("RGBA", image.size, (0, 0, 0, 0))
    od = ImageDraw.Draw(overlay)
    od.ellipse([sc(470), sc(-110), sc(760), sc(170)], fill=(96, 165, 250, 70))
    od.ellipse([sc(-130), sc(300), sc(190), sc(590)], fill=(147, 197, 253, 55))
    od.ellipse([sc(520), sc(300), sc(700), sc(480)], fill=(196, 181, 253, 45))
    overlay = overlay.filter(ImageFilter.GaussianBlur(sc(45)))
    image = Image.alpha_composite(image.convert("RGBA"), overlay)
    return image


def draw_centered(draw: ImageDraw.ImageDraw, y: float, text: str, font, fill) -> None:
    draw.text((sc(W / 2), sc(y)), text, font=font, fill=fill, anchor="mm")


def build() -> Image.Image:
    image = gradient_background()
    draw = ImageDraw.Draw(image)

    # Header: app icon + product name.
    title_font = load_font(EN_BOLD, 40)
    title = "RClick2"
    title_width = draw.textlength(title, font=title_font)
    icon_size = 60
    gap = 14
    total_width = icon_size + gap + title_width
    start_x = (W - total_width) / 2
    icon = Image.open(ICON_PATH).convert("RGBA").resize((sc(icon_size), sc(icon_size)), Image.LANCZOS)
    image.alpha_composite(icon, (sc(start_x), sc(24)))
    # Use an alpha-composited draw after pasting the icon.
    draw = ImageDraw.Draw(image)
    draw.text(
        (sc(start_x + icon_size + gap), sc(54)),
        title,
        font=title_font,
        fill=(15, 23, 42, 255),
        anchor="lm",
    )

    subtitle_font = load_font(CN_REGULAR, 12.5)
    draw_centered(
        draw,
        93,
        "macOS Finder 右键增强工具 · Finder context menu actions",
        subtitle_font,
        (100, 116, 139, 255),
    )

    # Main installation instruction.
    draw_centered(
        draw,
        122,
        "把 RClick2 拖入 Applications（应用程序）即可安装",
        load_font(CN_BOLD, 21),
        (15, 23, 42, 255),
    )
    draw_centered(
        draw,
        151,
        "Drag RClick2 into Applications to install",
        load_font(EN_REGULAR, 14.5),
        (71, 85, 105, 255),
    )

    # Framed icon drop spots (the Finder icons render on top of these).
    for center_x in (168, 492):
        x0, y0 = center_x - 66, 230 - 64
        x1, y1 = center_x + 66, 230 + 64
        draw.rounded_rectangle(
            [sc(x0), sc(y0), sc(x1), sc(y1)],
            radius=sc(30),
            fill=(255, 255, 255, 115),
            outline=(191, 219, 254, 220),
            width=sc(1.5),
        )

    # Arrow from the app to Applications.
    arrow_color = (37, 99, 235, 255)
    shadow = Image.new("RGBA", image.size, (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow)
    sd.line([(sc(266), sc(230)), (sc(388), sc(230))], fill=(37, 99, 235, 70), width=sc(10))
    shadow = shadow.filter(ImageFilter.GaussianBlur(sc(5)))
    image = Image.alpha_composite(image, shadow)
    draw = ImageDraw.Draw(image)
    draw.line([(sc(266), sc(230)), (sc(392), sc(230))], fill=arrow_color, width=sc(6))
    draw.ellipse([sc(259), sc(223), sc(273), sc(237)], fill=arrow_color)
    draw.polygon(
        [(sc(388), sc(213)), (sc(412), sc(230)), (sc(388), sc(247))],
        fill=arrow_color,
    )

    # Footer card: Gatekeeper first-launch note + Finder extension reminder.
    draw.rounded_rectangle(
        [sc(34), sc(318), sc(626), sc(430)],
        radius=sc(16),
        fill=(255, 255, 255, 210),
        outline=(219, 234, 254, 255),
        width=sc(1.2),
    )
    left = 54
    draw.text(
        (sc(left), sc(332)),
        "首次启动如被拦截：系统设置 → 隐私与安全性 → 仍要打开，或在终端执行：",
        font=load_font(CN_REGULAR, 12),
        fill=(51, 65, 85, 255),
        anchor="lm",
    )
    draw.text(
        (sc(left), sc(349)),
        "First launch if blocked: System Settings → Privacy & Security → Open Anyway, or run:",
        font=load_font(EN_REGULAR, 10.5),
        fill=(100, 116, 139, 255),
        anchor="lm",
    )
    draw.text(
        (sc(left), sc(366)),
        "$ xattr -dr com.apple.quarantine /Applications/RClick2.app",
        font=load_font(MONO, 11.5),
        fill=(29, 78, 216, 255),
        anchor="lm",
    )
    draw.text(
        (sc(left), sc(385)),
        "随后在 系统设置 → 隐私与安全性 → 扩展 中启用 RClick2 的 Finder 扩展",
        font=load_font(CN_REGULAR, 11.2),
        fill=(51, 65, 85, 255),
        anchor="lm",
    )
    draw.text(
        (sc(left), sc(401)),
        "Then enable the RClick2 Finder extension in System Settings → Privacy & Security → Extensions",
        font=load_font(EN_REGULAR, 10),
        fill=(100, 116, 139, 255),
        anchor="lm",
    )
    return image


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    image_2x = build().convert("RGB")
    image_1x = image_2x.resize((W, H), Image.LANCZOS)
    image_1x.save(OUT_DIR / "background.png", optimize=True)
    image_2x.save(OUT_DIR / "background@2x.png", optimize=True)
    print(f"wrote {OUT_DIR / 'background.png'} ({image_1x.size})")
    print(f"wrote {OUT_DIR / 'background@2x.png'} ({image_2x.size})")


if __name__ == "__main__":
    main()
