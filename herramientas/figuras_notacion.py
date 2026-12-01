# Figuras para la notación: piezas blancas de ChatGPT con el contorno un ~20 % más grueso.
import numpy as np
from PIL import Image, ImageFilter
import json, os, sys
base='/mnt/user-data/uploads/Desarrollo/AjedrezIA/AjedrezIA/Assets.xcassets/Piezas'
out='/mnt/user-data/outputs/figuras'
os.makedirs(out, exist_ok=True)
imgs={}
for L in 'KQRBN':
    im=Image.open(f'{base}/chatgpt_w{L}.imageset/w{L}.png').convert('RGBA')
    a=np.array(im).astype(float)
    lum=0.299*a[...,0]+0.587*a[...,1]+0.114*a[...,2]
    alpha=a[...,3]
    oscuro=(lum<90)&(alpha>128)
    # grosor del contorno: tramos oscuros en filas centrales
    largos=[]
    for y in range(80,260,10):
        fila=oscuro[y]; n=0
        for v in fila:
            if v: n+=1
            elif n: largos.append(n); n=0
    g=np.median([x for x in largos if x<20]) if largos else 6
    # trabajar a 4x: engordar el contorno un 20 % (la mitad por cada lado)
    k=4
    big=im.resize((320*k,320*k),Image.LANCZOS)
    b=np.array(big).astype(float)
    lumb=0.299*b[...,0]+0.587*b[...,1]+0.114*b[...,2]
    mask=((lumb<90)&(b[...,3]>128)).astype(np.uint8)*255
    extra=max(1,round(g*0.2*k/2))   # píxeles por lado a 4x
    m=Image.fromarray(mask).filter(ImageFilter.MaxFilter(2*extra+1))
    md=np.array(m)>128
    color=np.array([30,24,20,255],float)
    nb=b.copy()
    nuevo=md & ~(mask>0)
    nb[nuevo]=color
    res=Image.fromarray(nb.clip(0,255).astype(np.uint8)).resize((320,320),Image.LANCZOS)
    imgs[L]=res
    continue
    d=f'{out}/figura_{L}.imageset'; os.makedirs(d,exist_ok=True)
    res.save(f'{d}/figura_{L}.png')
    json.dump({"images":[{"filename":f"figura_{L}.png","idiom":"universal"}],"info":{"author":"xcode","version":1}},open(f'{d}/Contents.json','w'),indent=2)
    print(L,'grosor',g,'extra4x',extra,'tam',res.size)

top=min(im.getbbox()[1] for im in imgs.values()); bot=max(im.getbbox()[3] for im in imgs.values())
for L,res in imgs.items():
    bb=res.getbbox(); res=res.crop((bb[0],top,bb[2],bot))
    d=f'{out}/figura_{L}.imageset'; os.makedirs(d,exist_ok=True)
    res.save(f'{d}/figura_{L}.png')
    json.dump({"images":[{"filename":f"figura_{L}.png","idiom":"universal"}],"info":{"author":"xcode","version":1}},open(f'{d}/Contents.json','w'),indent=2)
    print(L,res.size)
