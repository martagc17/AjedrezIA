"""Icono 3 «Madera y rey» en todos los tamaños: iOS, macOS, tvOS (capas) y Top Shelf."""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter, ImageFont

P = Path("/mnt/user-data/uploads/Desarrollo/AjedrezIA/AjedrezIA/Assets.xcassets/Piezas")
OUT = Path("/mnt/user-data/outputs/icono3"); OUT.mkdir(parents=True, exist_ok=True)
CLARA, OSCURA = (0xF0, 0xD9, 0xB5), (0xB5, 0x88, 0x63)

def rey(alto):
    im = Image.open(P / "chatgpt_wK.imageset/wK.png").convert("RGBA")
    im = im.crop(im.getbbox()); r = alto / im.height
    return im.resize((round(im.width * r), round(alto)), Image.LANCZOS)

def madera(w, h, casilla, origen=(0, 0)):
    """Tablero de madera con viñeta suave."""
    im = Image.new("RGBA", (w, h)); d = ImageDraw.Draw(im)
    ox, oy = origen
    i0 = -int(ox // casilla) - 1; j0 = -int(oy // casilla) - 1
    for i in range(i0, i0 + int(w / casilla) + 3):
        for j in range(j0, j0 + int(h / casilla) + 3):
            x = ox + i * casilla; y = oy + j * casilla
            d.rectangle([x, y, x + casilla, y + casilla], fill=CLARA if (i + j) % 2 == 0 else OSCURA)
    m = min(w, h)
    dentro = Image.new("L", (w, h), 0)
    ImageDraw.Draw(dentro).rectangle([m * 0.16, m * 0.16, w - m * 0.16, h - m * 0.16], fill=255)
    dentro = dentro.filter(ImageFilter.GaussianBlur(m * 0.13))
    v = Image.new("RGBA", (w, h), (40, 20, 5, 0))
    v.putalpha(dentro.point(lambda a: round((255 - a) * 0.42)))
    return Image.alpha_composite(im, v)

def con_sombra(lienzo, pieza, x, y, escala):
    a = pieza.split()[3].point(lambda v: v * 110 // 255)
    s = Image.new("RGBA", pieza.size, (0, 0, 0, 0)); s.putalpha(a)
    m = round(100 * escala)
    capa = Image.new("RGBA", (pieza.width + 2 * m, pieza.height + 2 * m), (0, 0, 0, 0))
    capa.paste(s, (m, m + round(22 * escala)), s)
    capa = capa.filter(ImageFilter.GaussianBlur(26 * escala))
    lienzo.alpha_composite(capa, (x - m, y - m))
    lienzo.alpha_composite(pieza, (x, y))

def icono_cuadrado(S):
    f = madera(S, S, S / 4)
    k = rey(S * 720 / 1024)
    con_sombra(f, k, round((S - k.width) / 2), round(S * 900 / 1024 - k.height), S / 1024)
    return f

# iOS (cuadrado, opaco: el sistema redondea)
ios = icono_cuadrado(1024)
ios.convert("RGB").save(OUT / "icono1024.png")

# macOS: forma redondeada propia con margen y sombra (plantilla de Apple: 824 px en 1024)
def mac(S):
    base = 1024; lado = 824; r = 185
    contenido = icono_cuadrado(lado)
    mascara = Image.new("L", (lado, lado), 0)
    ImageDraw.Draw(mascara).rounded_rectangle([0, 0, lado - 1, lado - 1], radius=r, fill=255)
    lienzo = Image.new("RGBA", (base, base), (0, 0, 0, 0))
    sombra = Image.new("RGBA", (base, base), (0, 0, 0, 0))
    ImageDraw.Draw(sombra).rounded_rectangle([100, 112, 100 + lado, 112 + lado], radius=r, fill=(0, 0, 0, 90))
    lienzo.alpha_composite(sombra.filter(ImageFilter.GaussianBlur(18)))
    lienzo.paste(contenido, (100, 100), mascara)
    return lienzo.resize((S, S), Image.LANCZOS)
for s in (16, 32, 64, 128, 256, 512, 1024):
    mac(s).save(OUT / f"mac{s}.png")

# tvOS: capa trasera (tablero) y delantera (rey) — 400x240, 800x480, 1280x768
def tv(w, h, nombre):
    casilla = h / 3
    madera(w, h, casilla, origen=((w - casilla * 6) / 2 % casilla - casilla, 0)).convert("RGB").save(OUT / f"{nombre}_back.png")
    frente = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    k = rey(h * 0.80)
    con_sombra(frente, k, round((w - k.width) / 2), round(h * 0.90 - k.height), h / 1024)
    frente.save(OUT / f"{nombre}_front.png")
tv(400, 240, "tv"); tv(800, 480, "tv@2x"); tv(1280, 768, "tvstore")

# Top Shelf: franja de madera, rey a la izquierda y el nombre
fuente_path = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
def estante(w, h, nombre):
    f = madera(w, h, h / 4)
    oscuro = Image.new("RGBA", (w, h), (30, 15, 5, 70)); f = Image.alpha_composite(f, oscuro)
    k = rey(h * 0.78)
    x = round(w * 0.5 - h * 0.95)
    con_sombra(f, k, x, round(h * 0.90 - k.height), h / 1024)
    d = ImageDraw.Draw(f)
    fuente = ImageFont.truetype(fuente_path, round(h * 0.20))
    t = "Ajedrez IA"
    tx = x + k.width + round(h * 0.10); ty = round(h / 2 - h * 0.13)
    d.text((tx + round(h * 0.008), ty + round(h * 0.012)), t, font=fuente, fill=(0, 0, 0, 120))
    d.text((tx, ty), t, font=fuente, fill=(255, 250, 240, 255))
    f.convert("RGB").save(OUT / f"{nombre}.png")
estante(1920, 720, "shelf"); estante(3840, 1440, "shelf@2x")
estante(2320, 720, "shelfwide"); estante(4640, 1440, "shelfwide@2x")

# Hoja de muestra
hoja = Image.new("RGBA", (1700, 760), (0xF2, 0xF2, 0xF7, 255))
m = Image.new("L", (300, 300), 0); ImageDraw.Draw(m).rounded_rectangle([0, 0, 299, 299], radius=68, fill=255)
hoja.paste(ios.resize((300, 300), Image.LANCZOS), (40, 40), m)
hoja.alpha_composite(Image.open(OUT / "mac1024.png").resize((300, 300), Image.LANCZOS), (380, 40))
b = Image.open(OUT / "tvstore_back.png").convert("RGBA"); b.alpha_composite(Image.open(OUT / "tvstore_front.png"))
mt = Image.new("L", (600, 360), 0); ImageDraw.Draw(mt).rounded_rectangle([0, 0, 599, 359], radius=30, fill=255)
hoja.paste(b.resize((600, 360), Image.LANCZOS), (720, 40), mt)
hoja.paste(Image.open(OUT / "shelf.png").resize((1600, 600), Image.LANCZOS).crop((0, 0, 1600, 340)), (40, 400))
hoja.convert("RGB").save(OUT / "muestra.png")
print("ok")
