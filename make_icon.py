from PIL import Image, ImageDraw
import os, subprocess

S = 1024
img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
d = ImageDraw.Draw(img)
# macOS 图标规范：四周留白，圆角方形
m = 100
d.rounded_rectangle([m, m, S - m, S - m], radius=185, fill=(250, 248, 244, 255), outline=(229, 224, 216, 255), width=6)

ink = (44, 74, 110, 255)
clay = (184, 90, 58, 255)
forest = (58, 107, 82, 255)
line = (205, 198, 188, 255)
grey = (150, 143, 134, 255)

rows = [(330, forest, True), (512, ink, False), (694, ink, False)]
for y, color, done in rows:
    box = [250, y - 46, 342, y + 46]
    if done:
        d.rounded_rectangle(box, radius=14, fill=color)
        d.line([(272, y + 2), (292, y + 24), (324, y - 22)], fill=(255, 255, 255, 255), width=14, joint="curve")
    else:
        d.rounded_rectangle(box, radius=14, outline=color, width=12)
    d.rounded_rectangle([384, y - 16, 690 if y != 694 else 620, y + 16], radius=12, fill=grey if done else (34, 32, 30, 255))

# 右下角小陶土点：到点提醒
d.ellipse([700, 648, 792, 740], fill=clay)

os.makedirs("AppIcon.iconset", exist_ok=True)
for size in [16, 32, 128, 256, 512]:
    img.resize((size, size), Image.LANCZOS).save(f"AppIcon.iconset/icon_{size}x{size}.png")
    img.resize((size * 2, size * 2), Image.LANCZOS).save(f"AppIcon.iconset/icon_{size}x{size}@2x.png")
img.save("AppIcon-1024.png")
subprocess.run(["iconutil", "-c", "icns", "AppIcon.iconset", "-o", "AppIcon.icns"], check=True)
print("icon ok")
