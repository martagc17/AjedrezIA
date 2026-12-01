"""Genera propuestas de icono para Ajedrez IA (1024 px, sin redondear) y una hoja de comparación."""
import math, sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter, ImageFont, ImageChops

P = Path("/mnt/user-data/uploads/Desarrollo/AjedrezIA/AjedrezIA/Assets.xcassets/Piezas")
OUT = Path("/home/claude/iconos")
S = 1024

def pieza(nombre, alto):
    im = Image.open(next((P / f"chatgpt_{nombre}.imageset").glob("*.png"))).convert("RGBA")
    im = im.crop(im.getbbox())
    r = alto / im.height
    return im.resize((round(im.width * r), round(alto)), Image.LANCZOS)

def degradado(c1, c2, vertical=True):
    im = Image.new("RGB", (S, S))
    d = ImageDraw.Draw(im)
    for i in range(S):
        t = i / (S - 1)
        c = tuple(round(a + (b - a) * t) for a, b in zip(c1, c2))
        if vertical: d.line([(0, i), (S, i)], fill=c)
        else: d.line([(i, 0), (i, S)], fill=c)
    return im.convert("RGBA")

def radial(fondo, centro, color, radio, fuerza=1.0):
    capa = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(capa)
    for k in range(60, 0, -1):
        rr = radio * k / 60
        a = round(255 * fuerza * (1 - k / 60) ** 1.6)
        d.ellipse([centro[0] - rr, centro[1] - rr, centro[0] + rr, centro[1] + rr], fill=color + (a,))
    return Image.alpha_composite(fondo, capa.filter(ImageFilter.GaussianBlur(radio / 10)))

def sombra(im, desp=(0, 22), blur=26, opac=110):
    a = im.split()[3].point(lambda v: v * opac // 255)
    s = Image.new("RGBA", im.size, (0, 0, 0, 0)); s.putalpha(a)
    lienzo = Image.new("RGBA", (im.width + 200, im.height + 200), (0, 0, 0, 0))
    lienzo.paste(s, (100 + desp[0], 100 + desp[1]), s)
    return lienzo.filter(ImageFilter.GaussianBlur(blur))

def poner(fondo, im, cx, base_y=None, cy=None, con_sombra=True):
    x = round(cx - im.width / 2)
    y = round(cy - im.height / 2) if cy is not None else round(base_y - im.height)
    if con_sombra:
        s = sombra(im)
        fondo.alpha_composite(s, (x - 100, y - 100))
    fondo.alpha_composite(im, (x, y))

def destello(d, cx, cy, r, color, grosor=0.22):
    pts = []
    for i in range(8):
        ang = math.pi / 2 * (i // 2) + (math.pi / 4 if i % 2 else 0) - math.pi / 2
        rr = r if i % 2 == 0 else r * grosor
        pts.append((cx + rr * math.cos(ang), cy + rr * math.sin(ang)))
    d.polygon(pts, fill=color)

def tablero(fondo, x0, y0, lado, n, c1, c2, alpha=255):
    capa = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(capa)
    c = lado / n
    for i in range(n):
        for j in range(n):
            d.rectangle([x0 + i * c, y0 + j * c, x0 + (i + 1) * c, y0 + (j + 1) * c], fill=(c1 if (i + j) % 2 == 0 else c2) + (alpha,))
    return Image.alpha_composite(fondo, capa)

# 1 · Duolingo: verde, caballo blanco grande, destello amarillo
def duo():
    f = degradado((0x6A, 0xD8, 0x1A), (0x46, 0xA3, 0x02))
    f = radial(f, (512, 430), (255, 255, 255), 520, 0.35)
    poner(f, pieza("wN", 640), 500, base_y=850)
    d = ImageDraw.Draw(f)
    destello(d, 800, 230, 120, (0xFF, 0xD9, 0x00))
    destello(d, 880, 380, 50, (0xFF, 0xF4, 0xB0))
    return f

# 2 · Noche: azul marino, halo, caballo blanco y destello dorado (IA)
def noche():
    f = degradado((0x1B, 0x2A, 0x4E), (0x0B, 0x12, 0x24))
    f = tablero(f, 0, 560, S, 8, (0xFF, 0xFF, 0xFF), (0x00, 0x00, 0x00), 0)
    capa = Image.new("RGBA", (S, S)); d = ImageDraw.Draw(capa)
    c = S / 8
    for i in range(8):
        for j in range(4, 8):
            if (i + j) % 2 == 0:
                d.rectangle([i * c, j * c, (i + 1) * c, (j + 1) * c], fill=(255, 255, 255, round(10 + 8 * (j - 4))))
    f = Image.alpha_composite(f, capa)
    f = radial(f, (512, 470), (0x5B, 0x8C, 0xFF), 460, 0.55)
    poner(f, pieza("wN", 620), 512, base_y=860)
    d = ImageDraw.Draw(f)
    destello(d, 790, 240, 115, (0xFF, 0xC9, 0x4A))
    destello(d, 230, 300, 45, (0xFF, 0xE7, 0xA6))
    return f

# 3 · Madera: tablero de madera en perspectiva plana y rey
def madera():
    f = degradado((0xC8, 0x8D, 0x55), (0x8A, 0x55, 0x2B))
    f = tablero(f, 0, 0, S, 4, (0xF0, 0xD9, 0xB5), (0xB5, 0x88, 0x63))
    f = radial(f, (512, 600), (0, 0, 0), 600, 0.0)
    viñeta = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(viñeta)
    for k in range(40):
        d.rectangle([k * 6, k * 6, S - k * 6, S - k * 6], outline=(40, 20, 5, max(0, 90 - k * 3)), width=6)
    f = Image.alpha_composite(f, viñeta)
    poner(f, pieza("wK", 720), 512, base_y=900)
    return f

# 4 · Profesor: caballo con birrete sobre azul Duolingo
def profesor():
    f = degradado((0x2A, 0xC0, 0xFF), (0x10, 0x8E, 0xD0))
    f = radial(f, (480, 520), (255, 255, 255), 480, 0.3)
    n = pieza("wN", 600)
    poner(f, n, 520, base_y=900)
    d = ImageDraw.Draw(f)
    # birrete inclinado sobre la cabeza
    cx, cy = 560, 290
    def rot(px, py, ang=-12):
        a = math.radians(ang); px -= cx; py -= cy
        return (cx + px * math.cos(a) - py * math.sin(a), cy + px * math.sin(a) + py * math.cos(a))
    gorro = [rot(cx - 120, cy + 20), rot(cx + 120, cy + 20), rot(cx + 110, cy + 95), rot(cx - 110, cy + 95)]
    d.polygon(gorro, fill=(0x1F, 0x23, 0x2B))
    tapa = [rot(cx, cy - 75), rot(cx + 230, cy), rot(cx, cy + 70), rot(cx - 230, cy)]
    d.polygon(tapa, fill=(0x2B, 0x31, 0x3B))
    d.line([rot(cx, cy), rot(cx + 175, cy + 20), rot(cx + 175, cy + 150)], fill=(0xFF, 0xC8, 0x00), width=12)
    x, y = rot(cx + 175, cy + 160)
    d.ellipse([x - 22, y - 10, x + 22, y + 34], fill=(0xFF, 0xC8, 0x00))
    return f

# 5 · Blanco y negro: diagonal, dos caballos enfrentados
def duelo():
    f = Image.new("RGBA", (S, S), (0xF4, 0xF1, 0xEA, 255))
    d = ImageDraw.Draw(f)
    d.polygon([(S, 0), (S, S), (0, S)], fill=(0x1E, 0x1F, 0x24))
    bn = pieza("bN", 470)
    wn = pieza("wN", 470).transpose(Image.FLIP_LEFT_RIGHT)
    poner(f, bn, 330, base_y=560)
    poner(f, wn, 700, base_y=930)
    destello(d, 840, 170, 80, (0x58, 0xCC, 0x02))
    return f

# 6 · Bocadillo: el profesor habla; caballo dentro de un globo de chat
def bocadillo():
    f = degradado((0x7B, 0x4D, 0xFF), (0x4A, 0x2B, 0xC9))
    f = radial(f, (512, 450), (255, 255, 255), 500, 0.25)
    capa = Image.new("RGBA", (S, S), (0, 0, 0, 0)); d = ImageDraw.Draw(capa)
    d.rounded_rectangle([150, 150, 874, 760], radius=150, fill=(255, 255, 255, 255))
    d.polygon([(300, 720), (430, 740), (250, 890)], fill=(255, 255, 255, 255))
    s = sombra(capa.crop((0, 0, S, S)), blur=30, opac=90)
    f.alpha_composite(s, (-100, -100)); f = Image.alpha_composite(f, capa)
    poner(f, pieza("bN", 470), 512, base_y=700, con_sombra=False)
    d = ImageDraw.Draw(f)
    destello(d, 770, 250, 70, (0xFF, 0xB0, 0x20))
    return f

def redondear(im):
    m = Image.new("L", (S, S), 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, S - 1, S - 1], radius=230, fill=255)
    out = Image.new("RGBA", (S, S), (0, 0, 0, 0)); out.paste(im, (0, 0), m)
    return out

opciones = [
    ("1", "Verde Duolingo", duo),
    ("2", "Noche + IA", noche),
    ("3", "Madera y rey", madera),
    ("4", "Profesor (birrete)", profesor),
    ("5", "Blanco contra negro", duelo),
    ("6", "Globo del profesor", bocadillo),
]
actual = Image.open("/mnt/user-data/uploads/Desarrollo/AjedrezIA/AjedrezIA/Assets.xcassets/AppIcon.appiconset/icono1024.png").convert("RGBA").resize((S, S))

celda, margen, texto = 300, 40, 60
cols = 4
items = [("0", "Actual", lambda: actual)] + opciones
filas = math.ceil(len(items) / cols)
hoja = Image.new("RGBA", (cols * (celda + margen) + margen, filas * (celda + texto + margen) + margen), (0xF2, 0xF2, 0xF7, 255))
fuente = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 26)
dh = ImageDraw.Draw(hoja)
for k, (n, nombre, fn) in enumerate(items):
    im = fn()
    if n != "0": im.convert("RGB").save(OUT / f"icono_{n}.png")
    r = redondear(im).resize((celda, celda), Image.LANCZOS)
    x = margen + (k % cols) * (celda + margen); y = margen + (k // cols) * (celda + texto + margen)
    hoja.alpha_composite(r, (x, y))
    etiqueta = nombre if n == "0" else f"{n}. {nombre}"
    w = dh.textlength(etiqueta, font=fuente)
    dh.text((x + (celda - w) / 2, y + celda + 14), etiqueta, fill=(0x1C, 0x1C, 0x1E), font=fuente)
hoja.convert("RGB").save(OUT / "opciones_icono.png")
print("ok")
