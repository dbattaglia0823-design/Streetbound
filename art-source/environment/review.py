"""Write a portable comparison sheet for one staged production run."""
import base64
import html
import io
from pathlib import Path

from PIL import Image


def picture(path):
    with Image.open(path) as im:
        im.thumbnail((560,400),Image.Resampling.LANCZOS)
        buffer=io.BytesIO()
        im.save(buffer,"WEBP",quality=89)
    return '<img alt="'+html.escape(path.stem)+'" src="data:image/webp;base64,'+base64.b64encode(buffer.getvalue()).decode()+'">'


def comparison(root,stage,specs,names,vehicles=False):
    rows=[]
    for name in names:
        kind,w,d,key,*rest=specs[name]
        original=root/"assets"/("Vehicles" if vehicles else "Map Building Assets")/(rest[2] if vehicles else rest[0])
        views=(original,stage/(name+".webp"),stage/(key+".review.webp"))
        rows.append('<h2>'+html.escape(name)+f' · {w} × {d} m</h2><section>'+
                    ''.join(picture(path) for path in views)+'</section>')
    for view in ("square","yard","street","freight","rain","street_dusk"):
        shots=[stage/(phase+"-"+view+".png") for phase in ("before","after")]
        if all(p.is_file() for p in shots):
            rows.append("<h2>Godot · "+view+"</h2><section>"+''.join(picture(path) for path in shots)+'</section>')
    path=stage/"review.html"
    path.write_text("""<!doctype html><meta charset="utf-8"><title>Streetbound — Skyline</title>
<style>body{background:#171c21;color:#edf2ed;max-width:1200px;margin:4%;font:16px system-ui}
section{display:flex;gap:1rem}img{object-fit:contain;flex:1;min-width:0;height:25vw;background:#262d34}
h2{font-size:1rem;margin-top:2rem}</style>
<h1>Skyline / Staged renders</h1><p>Original artwork · overhead candidate · editable model</p>"""+
                    ''.join(rows),encoding="utf-8")
    return path
