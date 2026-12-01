"""Generate the Lumora app icon + launch logo (no external assets)."""
import math, sys
from PIL import Image, ImageDraw, ImageFilter

S = 1024
out_dir = sys.argv[1]


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(len(a)))


def background():
    img = Image.new("RGB", (S, S))
    px = img.load()
    top, bottom = (28, 27, 31), (6, 6, 8)
    for y in range(S):
        c = lerp(top, bottom, y / S)
        for x in range(S):
            px[x, y] = c
    # soft warm glow behind the lens
    glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse((212, 212, 812, 812), fill=(255, 170, 60, 70))
    glow = glow.filter(ImageFilter.GaussianBlur(120))
    img.paste(glow, (0, 0), glow)
    return img


def ring(size, r_out, r_in, c1, c2, c3):
    """Angular gradient ring (amber -> coral -> amber)."""
    ss = 2
    n = size * ss
    img = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    px = img.load()
    cx = cy = n / 2
    ro, ri = r_out * ss, r_in * ss
    for y in range(n):
        for x in range(n):
            dx, dy = x - cx, y - cy
            d = math.hypot(dx, dy)
            if ri <= d <= ro:
                th = math.atan2(dy, dx) + 0.5
                t = (math.sin(th) + 1) / 2  # 0 = top, 1 = bottom, continuous
                col = lerp(c2, c1, t * 2) if t < 0.5 else lerp(c1, c3, (t - 0.5) * 2)
                # bevel shading
                edge = (d - ri) / (ro - ri)
                shade = 0.82 + 0.18 * math.sin(edge * math.pi)
                px[x, y] = (int(col[0] * shade), int(col[1] * shade), int(col[2] * shade), 255)
    return img.resize((size, size), Image.LANCZOS)


def lens_core(size, r):
    ss = 2
    n = size * ss
    img = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    px = img.load()
    c = n / 2
    R = r * ss
    for y in range(n):
        for x in range(n):
            d = math.hypot(x - c, y - c)
            if d <= R:
                t = d / R
                base = lerp((34, 30, 44), (8, 8, 12), t ** 0.8)
                px[x, y] = base + (255,)
    img = img.resize((size, size), Image.LANCZOS)
    d = ImageDraw.Draw(img)
    # inner aperture ring
    m = size / 2
    rr = r * 0.62
    d.ellipse((m - rr, m - rr, m + rr, m + rr), outline=(255, 196, 92, 60), width=3)
    # glass reflections
    hl = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    hd = ImageDraw.Draw(hl)
    hd.ellipse((m - r * 0.52, m - r * 0.62, m - r * 0.12, m - r * 0.22), fill=(255, 255, 255, 120))
    hd.ellipse((m + r * 0.22, m + r * 0.26, m + r * 0.36, m + r * 0.40), fill=(255, 210, 140, 110))
    hl = hl.filter(ImageFilter.GaussianBlur(10))
    img.alpha_composite(hl)
    return img


def lens_glyph(size):
    g = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    r = ring(size, size * 0.40, size * 0.29, (255, 196, 86), (255, 118, 72), (255, 220, 140))
    g.alpha_composite(r)
    core = lens_core(size, int(size * 0.27))
    g.alpha_composite(core)
    return g


icon = background().convert("RGBA")
glyph = lens_glyph(820)
# subtle drop shadow
shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
sd = ImageDraw.Draw(shadow)
sd.ellipse((200, 230, 824, 854), fill=(0, 0, 0, 160))
shadow = shadow.filter(ImageFilter.GaussianBlur(40))
icon.alpha_composite(shadow)
icon.alpha_composite(glyph, ((S - 820) // 2, (S - 820) // 2))
# small amber "status" dot like a recording light
d = ImageDraw.Draw(icon)
d.ellipse((770, 214, 812, 256), fill=(255, 190, 80, 255))
icon.convert("RGB").save(f"{out_dir}/AppIcon.appiconset/icon-1024.png")

logo = lens_glyph(600)
logo.save(f"{out_dir}/LaunchLogo.imageset/launch-logo.png")
icon.convert("RGB").resize((512, 512), Image.LANCZOS).save("/home/claude/lumora-icon-preview.png")
print("done")
