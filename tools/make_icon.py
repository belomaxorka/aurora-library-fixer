"""Generate assets/icon.png (Aurora script icon) - a stack of game cases with a check mark."""
from PIL import Image, ImageDraw

S = 256
img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
d = ImageDraw.Draw(img)
# background: Xbox-green rounded square
d.rounded_rectangle((8, 8, S - 8, S - 8), radius=44, fill=(16, 124, 16, 255))
d.rounded_rectangle((8, 8, S - 8, S - 8), radius=44, outline=(255, 255, 255, 60), width=4)
# three game cases (library)
cases = [(48, 60, 98, 196), (106, 60, 156, 196), (164, 60, 214, 196)]
for i, (x0, y0, x1, y1) in enumerate(cases):
    d.rounded_rectangle((x0, y0, x1, y1), radius=8, fill=(245, 245, 245, 255))
    d.rectangle((x0, y0, x1, y0 + 20), fill=(16, 124, 16, 255) if i != 1 else (200, 200, 200, 255))
    d.rounded_rectangle((x0, y0, x1, y1), radius=8, outline=(30, 30, 30, 255), width=3)
# check mark badge
d.ellipse((150, 150, 236, 236), fill=(255, 255, 255, 255), outline=(30, 30, 30, 255), width=4)
d.line((170, 194, 188, 212, 218, 170), fill=(16, 124, 16, 255), width=12, joint="curve")
img = img.resize((128, 128), Image.LANCZOS)
img.save("assets/icon.png")
print("assets/icon.png")
