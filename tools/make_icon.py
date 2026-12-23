"""生成 XHX2API 的 App 图标（1024×1024）：浣熊眼罩 + 橙色渐变底。"""
from PIL import Image, ImageDraw

SIZE = 1024

# 线性渐变底：左上亮橙 → 右下深橙
table = Image.new("RGB", (SIZE, SIZE))
px = table.load()
c1 = (240, 112, 47)
c2 = (201, 78, 20)
for y in range(SIZE):
    for x in range(SIZE):
        t = (x + y) / (2 * (SIZE - 1))
        px[x, y] = (
            int(c1[0] + (c2[0] - c1[0]) * t),
            int(c1[1] + (c2[1] - c1[1]) * t),
            int(c1[2] + (c2[2] - c1[2]) * t),
        )

img = table.convert("RGBA")
d = ImageDraw.Draw(img)

# 浣熊眼罩：深色圆角带
band = (140, 360, 884, 664)
d.rounded_rectangle(band, radius=150, fill=(42, 26, 18, 235))

# 两只眼睛：白色椭圆 + 深色瞳孔
for cx in (350, 674):
    d.ellipse((cx - 95, 440, cx + 95, 600), fill=(255, 255, 255, 255))
    d.ellipse((cx - 40, 486, cx + 40, 566), fill=(42, 26, 18, 255))
    d.ellipse((cx - 16, 498, cx + 8, 522), fill=(255, 255, 255, 235))

# 鼻子
d.ellipse((470, 690, 554, 754), fill=(255, 255, 255, 220))
d.ellipse((492, 706, 532, 740), fill=(42, 26, 18, 235))

# 两只耳朵
for cx in (250, 774):
    d.ellipse((cx - 92, 150, cx + 92, 334), fill=(255, 255, 255, 60))
    d.ellipse((cx - 50, 196, cx + 50, 296), fill=(42, 26, 18, 120))

img.convert("RGB").save("XHX2API/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png", "PNG")
print("icon written")
