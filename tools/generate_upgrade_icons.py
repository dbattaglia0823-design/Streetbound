"""Author new original, transparent catalog component illustrations.

No external artwork or raster processing. Coordinates are deliberately
simplified for a 50–76px game icon, with physical silhouette variants.
Run from the repository root. The checked-in SVGs are the runtime assets.
"""
from pathlib import Path
import json
import math

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets/ui/upgrade_icons"
OUT.mkdir(exist_ok=True)
INK = "#15202a"
HIGHLIGHT = "#e8f3f7"
MUTED = "#91a9b6"

def path(d, fill="url(#steel)", stroke=INK, width=2.4, extra=""):
    return f'<path d="{d}" fill="{fill}" stroke="{stroke}" stroke-width="{width}" stroke-linejoin="round" stroke-linecap="round" {extra}/>'
def rect(x,y,w,h,fill="url(#steel)",rx=3,stroke=INK,width=2.2):
    return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{rx}" fill="{fill}" stroke="{stroke}" stroke-width="{width}"/>'
def ellipse(x,y,rx,ry,fill="url(#steel)",stroke=INK,width=2.2):
    return f'<ellipse cx="{x}" cy="{y}" rx="{rx}" ry="{ry}" fill="{fill}" stroke="{stroke}" stroke-width="{width}"/>'
def circle(x,y,r,fill="url(#steel)",stroke=INK,width=2.2):
    return ellipse(x,y,r,r,fill,stroke,width)
def line(d,color=HIGHLIGHT,width=2.2):
    return path(d,"none",color,width)
def group(body, transform):
    return f'<g transform="{transform}">{body}</g>'
def bolt(x,y,r=2.7):
    return circle(x,y,r,"url(#steel)",INK,1.1)+line(f"M{x-r*.45} {y}h{r*.9}",INK,1.1)
def flange(x,y,rx,ry):
    return ellipse(x,y,rx,ry,"url(#steel)")+ellipse(x,y,rx*.63,ry*.63,"#273946",INK,1.3)
def prism(x,y,w,h,dx=11,dy=-10,face="url(#metal)"):
    return (
      path(f"M{x} {y}l{dx} {dy}h{w}l{-dx} {-dy}z","url(#steel)")
      +path(f"M{x+w} {y}l{dx} {dy}v{h}l{-dx} {-dy}z","url(#deep)")
      +rect(x,y,w,h,face,2))
def wrap(body,accent):
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256" viewBox="0 0 128 128">
<defs>
  <linearGradient id="steel" x1="0%" y1="0%" x2="85%" y2="100%"><stop stop-color="#f9fcff"/><stop offset=".25" stop-color="#c8dae3"/><stop offset=".55" stop-color="#77939f"/><stop offset=".72" stop-color="#a7c2cb"/><stop offset="1" stop-color="#38515f"/></linearGradient>
  <linearGradient id="metal" x1="0%" y1="0%" x2="90%" y2="100%"><stop stop-color="#c6dce5"/><stop offset=".4" stop-color="#809ba9"/><stop offset="1" stop-color="#334d5a"/></linearGradient>
  <linearGradient id="deep"><stop stop-color="#556b78"/><stop offset="1" stop-color="#23333e"/></linearGradient>
  <linearGradient id="rubber" x1="0" x2="1" y1="0" y2="1"><stop stop-color="#687781"/><stop offset=".37" stop-color="#3d4b53"/><stop offset="1" stop-color="#1e2930"/></linearGradient>
  <linearGradient id="accent" x1="0" y1="0" x2="1" y2="1"><stop stop-color="#f1f6f5"/><stop offset=".25" stop-color="{accent}"/><stop offset="1" stop-color="#30404b"/></linearGradient>
  <radialGradient id="hole"><stop stop-color="#101a22"/><stop offset="1" stop-color="#405563"/></radialGradient>
</defs>
<ellipse cx="65" cy="114" rx="49" ry="6" fill="#060b10" opacity=".48"/>
{body}
</svg>'''

# Block architecture, intake topology and accessory silhouettes deliberately vary.
def engine(kind):
    if kind=="street":
        b=prism(21,47,76,49,11,-11)
        b+=prism(24,34,72,17,7,-8,"url(#accent)")
        for i in range(4):
            x=32+i*16
            b+=path(f"M{x} 55v19q0 9 8 10h4v-8l-4-1V55","url(#steel)",INK,1.6)
            b+=bolt(x+4,39)
        b+=prism(34,23,47,11,4,-5,"url(#deep)")
        b+=flange(89,81,13,13)+flange(89,81,5,5)
        b+=line("M22 87h49",MUTED,2.5)
    elif kind=="torque":
        # Broad V block, twin banks and prominent intake manifold.
        b=path("M13 53l28-29 52 3 23 31-12 47H28z","url(#metal)")
        b+=path("M15 46l21-29 24 10-10 43-30-7z","url(#accent)")
        b+=path("M67 26l25-10 26 30-8 20-33 6z","url(#accent)")
        b+=path("M39 28l25-10 25 13-10 31-28 3z","url(#steel)")
        for x,y in [(29,33),(33,45),(37,56),(92,33),(97,45),(101,56)]:
            b+=bolt(x,y)
        b+=rect(39,77,61,23,"url(#deep)",4)
        b+=flange(32,89,15,15)+flange(32,89,6,6)+flange(72,88,12,12)
        b+=line("M30 22l21 9m27-3l16-7",HIGHLIGHT,2)
    elif kind=="high-rpm":
        b=prism(24,60,75,37,10,-12)
        b+=prism(22,47,78,16,9,-8,"url(#accent)")
        for i in range(4):
            x=31+i*20
            b+=path(f"M{x-5} 24l-2 26h15l-2-26z","url(#metal)")
            b+=flange(x+1,24,10,6)
        b+=path("M29 68h8v12q3 8 13 8h34v8H48q-18 0-19-14z","url(#steel)")
        b+=path("M49 67h8v12q2 4 12 4h27v7H67q-18 0-18-11z","url(#steel)")
        b+=flange(101,85,9,10)+line("M26 49h70",HIGHLIGHT,2)
    else:
        # Compact cut-away alloy housing, skeletal ribs and lightweight cover.
        b=path("M26 51l13-11h57l13 13-7 40-18 13H33L20 91z","url(#steel)")
        b+=path("M29 46l15-17h45l10 17-15 14H40z","url(#deep)")
        b+=path("M37 30l11-13h37l11 13-12 13H47z","url(#accent)")
        for x in [39,53,67,81]:
            b+=path(f"M{x} 61l-3 29h8l5-29z","url(#deep)",INK,1.8)
        for p in [(31,57),(95,57),(31,96),(84,96)]:
            b+=bolt(*p)
        b+=flange(100,78,14,17)+flange(100,78,6,8)
        b+=line("M47 19h37M31 53l11-10",HIGHLIGHT,2)
    return b

def turbo(kind):
    # Different compressor dimensions, housing/outlet and twin-scroll feed.
    cx,cy,r={"quick-spool":(54,62,29),"balanced":(52,66,34),"peak-boost":(52,66,40),"midrange":(49,65,33)}[kind]
    b=path(f"M{cx-7} {cy-r-10}q{r+33} -7 {r+39} 21l-3 20-24-3q14 25-11 39Q{cx-r-9} {cy+r+8} {cx-r-9} {cy}q-3-{r} {r+18}-{r+10}z","url(#steel)")
    if kind=="quick-spool":
        b+=rect(82,33,30,14,"url(#deep)",3)+flange(112,40,7,9)
    elif kind=="balanced":
        b+=path("M72 31h24l17 12v21H91V50H72z","url(#metal)")+flange(113,55,6,12)
    elif kind=="peak-boost":
        b+=path("M70 22h26l18 16v29H94V43H70z","url(#accent)")+flange(113,53,8,15)
        b+=path("M66 98h43v11H66z","url(#deep)")
    else:
        b+=path("M73 33h24l16 10v19H91V48H73z","url(#steel)")+flange(113,53,6,12)
        b+=path("M66 89h23v-13h9v27H68z","url(#metal)")+flange(98,89,8,12)
    b+=circle(cx,cy,r,"url(#deep)")+circle(cx,cy,r-6,"url(#steel)")
    b+=circle(cx,cy,r-11,"url(#hole)")
    lobes={"quick-spool":7,"balanced":9,"peak-boost":10,"midrange":8}[kind]
    for i in range(lobes):
        x=cx;y=cy;rr=r-13
        blade=path(f"M{x-3} {y-3}Q{x+5} {y-rr*.55} {x+2} {y-rr}l5 5q4 11-7 {rr-5}z","url(#metal)","#b2c8d2",.65)
        b+=group(blade,f"rotate({360*i/lobes:.2f} {cx} {cy})")
    b+=circle(cx,cy,5.2,"url(#steel)")+bolt(cx,cy,2.2)
    b+=line(f"M{cx-r+1} {cy-7}q-2 {-r*.46} {r*.7} {-r*.75}",HIGHLIGHT,2.5)
    if kind=="midrange":
        b+=rect(14,100,30,9,"url(#accent)",2)
    return b

def roots():
    b=prism(17,40,79,57,12,-12,"url(#metal)")
    b+=path("M21 34l13-16h60l13 16-12 10H34z","url(#accent)")
    b+=rect(24,46,65,36,"#293f4d",6)
    for x in (45,68):
        b+=path(f"M{x-8} 49q11-6 17 2l-3 7 7 6-6 13-17-1-5-12 6-6z","url(#steel)",INK,1.8)
        b+=circle(x,63,4,"#3d5360",INK,1.2)
    b+=rect(25,87,64,7,"url(#steel)",2)
    b+=path("M89 54h14v23H90z","url(#deep)")
    b+=flange(105,67,15,19)+flange(105,67,7,10)
    b+=line("M22 40h63M24 86h60",HIGHLIGHT,2.5)
    for x,y in [(21,45),(87,45),(21,91),(87,91)]:b+=bolt(x,y)
    return b

def gear(kind):
    # Bell housing and casing length distinguish actual drivetrain roles.
    if kind=="launch":
        b=path("M13 47l15-19 43 1 26 14 4 43-16 20H29L13 84z","url(#metal)")
        b+=flange(26,69,22,36)+flange(26,69,14,23)
        b+=rect(47,39,43,56,"url(#accent)",6)
        for y in [45,58,71,84]:b+=line(f"M49 {y}h38",HIGHLIGHT,3)
        b+=rect(89,57,27,22,"url(#steel)",4)+flange(116,68,6,11)
        b+=circle(65,101,9,"url(#deep)")+bolt(65,101)
    elif kind=="top-speed":
        b=path("M9 41l21-21 22 8 22 17 38 19 5 14-14 10-38-7-22 18-25-8z","url(#metal)")
        b+=flange(22,58,17,36)+flange(22,58,10,23)
        b+=path("M39 34l25 18 36 18-1 13L65 75 42 88z","url(#deep)")
        for x,y in [(44,48),(55,55),(67,62),(81,69)]:
            b+=line(f"M{x} {y}l-4 23",HIGHLIGHT,3)
        b+=rect(104,69,17,9,"url(#steel)",2)
        b+=path("M46 89l18-8 20 5-10 11H51z","url(#accent)")
    elif kind=="track":
        b=path("M16 48l20-18h42l25 18v37L82 100H33L16 85z","url(#deep)")
        b+=flange(24,65,17,32)+flange(24,65,10,21)
        b+=prism(43,46,47,45,7,-6,"url(#metal)")
        for y in [50,63,76]:b+=line(f"M45 {y}h43",HIGHLIGHT,3)
        b+=path("M68 38V18l14-7 6 7-10 9v13z","url(#steel)")
        b+=rect(101,56,15,23,"url(#accent)",3)+flange(116,68,6,10)
    else:
        b=path("M11 44l20-21 28 4 20 17 23 12 5 20-13 13-32-3-22 15-27-14z","url(#metal)")
        b+=flange(23,61,18,36)+flange(23,61,11,24)
        b+=path("M41 36l19 4 20 18v22L59 92 39 83z","url(#accent)")
        for x in [45,54,63,72]:b+=line(f"M{x} 49l-3 29",HIGHLIGHT,2.2)
        b+=rect(100,60,21,12,"url(#steel)",2)
    return b

def tire(kind):
    # Actual tread and section width drive the geometry. Wheel shown 3/4.
    width,outer,inner={"allround":(24,37,23),"grip":(25,39,23),"drift":(19,36,23),"drag":(38,40,25),"gravel":(27,38,21),"dirt":(31,42,21),"sand":(38,42,22)}[kind]
    cx=70;cy=64
    back=cx-width
    b=ellipse(back,cy,34,outer,"url(#rubber)",INK,3)
    b+=path(f"M{back} {cy-outer}l{width} 0q{31} 7 31 {outer}t-31 {outer}h-{width}q-29-7-29-{outer}t29-{outer}z","url(#rubber)")
    # Broad center tread band is visibly different.
    if kind=="drag":
        for i in range(3):
            b+=line(f"M{back-16+i*8} {cy-outer+5}q-15 35 -2 70","#91a2aa",1.8)
    elif kind in ["gravel","dirt","sand"]:
        step=12 if kind=="sand" else 10 if kind=="dirt" else 8
        for j in range(8):
            y=cy-outer+6+j*step
            if y>cy+outer-4:break
            offset=int(math.sin(j*.65)*6)
            if kind=="sand":
                b+=path(f"M{back-22+offset} {y}l{width+4} 3 3 7-{width+5} -2z","url(#deep)","#8296a0",1.8)
            elif kind=="dirt":
                b+=rect(back-21+offset,y,13,7,"url(#deep)",1,"#95a6ad",1.4)
                b+=rect(back-4+offset,y+4,16,8,"url(#deep)",1,"#95a6ad",1.4)
            else:
                for k in range(2):
                    b+=rect(back-19+offset+k*13,y+(k%2)*3,9,5,"url(#deep)",1,"#9aabb3",1.2)
    elif kind=="drift":
        for y in range(32,99,13):
            b+=line(f"M{back-23} {y}l{width+7} 9","#a6b4bc",2.5)
    elif kind=="grip":
        for x in [back-18,back-6,back+5]:
            b+=line(f"M{x} {cy-outer+6}q-15 35 0 {2*outer-13}","#acbac1",2)
    else:
        for y in range(31,100,11):
            b+=line(f"M{back-24} {y}l14 5 11-4","#9aabb3",2)
    b+=ellipse(cx,cy,33,outer,"url(#rubber)",INK,3)
    b+=ellipse(cx,cy,28,outer-5,"#26333c","#8399a3",2)
    b+=ellipse(cx,cy,inner,outer-13,"url(#steel)")
    b+=ellipse(cx,cy,inner-5,outer-18,"url(#hole)",INK,1.6)
    spokes=5 if kind in ["allround","drift","sand"] else 6
    for i in range(spokes):
        ray=path(f"M{cx-3} {cy+2}l-3 {-outer+19}h7l4 {outer-19}z","url(#steel)",INK,1.35)
        b+=group(ray,f"rotate({i*360/spokes:.2f} {cx} {cy})")
    b+=ellipse(cx,cy,7,8,"url(#steel)")+bolt(cx,cy,3)
    b+=line(f"M{cx-29} {cy-8}q-2 -18 15 -25",HIGHLIGHT,2)
    return b

def shock(x,y,w,h,coils,accent="url(#accent)"):
    b=rect(x-w*.24,y,w*.48,10,"url(#steel)",3)
    b+=rect(x-w*.12,y+9,w*.24,h-17,"url(#steel)",2)
    b+=rect(x-w*.26,y+h*.53,w*.52,h*.41,"url(#metal)",4)
    top=y+15;bottom=y+h-16;span=(bottom-top)/max(1,coils)
    for i in range(coils):
        z=top+i*span
        b+=path(f"M{x-w*.49} {z}q{w*.5} -5 {w*.98} 1l-3 5q-{w*.42} -4-{w*.92} -1z",accent,INK,1.7)
        b+=line(f"M{x-w*.4} {z+1}q{w*.4} -3 {w*.8} 0",HIGHLIGHT,1.4)
    b+=rect(x-w*.33,y+h-11,w*.66,10,"url(#deep)",3)
    b+=circle(x,y+h-5,5,"url(#steel)",INK,1.5)
    return b

def suspension(kind):
    # A physically distinct silhouette for each tune.
    if kind=="grip":
        b=group(shock(57,24,41,81,6),"rotate(30 57 64)")
        b+=path("M15 101l57-18 21 19-19 8-46 2z","url(#steel)")
    elif kind=="drift":
        b=group(shock(38,20,32,83,6),"rotate(19 38 62)")
        b+=path("M60 69l23-28 22 13-4 15-14-4-11 17 20 15-7 15-29-20-5-13z","url(#metal)")
        b+=circle(87,53,7,"url(#accent)")+flange(88,104,7,6)
    elif kind=="balanced":
        b=group(shock(57,15,35,96,7),"rotate(28 57 63)")
        b+=group(shock(79,30,22,69,5),"rotate(28 79 65)")
    elif kind=="precision":
        b=group(shock(55,20,35,89,6),"rotate(21 55 61)")
        b+=path("M67 28l18-12 21 9-2 10-23 5z","url(#steel)")
        b+=rect(88,43,14,36,"url(#accent)",5)+flange(95,43,6,4)
        b+=line("M89 78q-9 12-23 3",MUTED,4)
    elif kind=="gravel":
        b=group(shock(46,13,42,102,7),"rotate(18 46 64)")
        b+=rect(84,29,23,50,"url(#deep)",8)+rect(88,33,15,35,"url(#accent)",4)
        b+=path("M95 78v10q-5 8-20 7","none","#c7d7dc",5)
    elif kind=="dirt":
        b=group(shock(44,10,32,110,9),"rotate(24 44 65)")
        b+=group(shock(83,18,26,95,7),"rotate(24 83 65)")
        b+=path("M71 99l31-6 13 10-5 9H78z","url(#steel)")
    else:
        b=group(shock(64,9,49,111,5),"rotate(24 64 64)")
        b+=path("M9 95l22-12 18 12-4 12H18z","url(#metal)")
        b+=line("M23 94l13 5",HIGHLIGHT,3)
    return b

def bottle(x,y,w,h):
    b=rect(x,y+15,w,h-15,"url(#accent)",w*.40)
    b+=path(f"M{x+w*.30} {y+15}v-9h{w*.40}v9z","url(#steel)")
    b+=rect(x+w*.22,y,w*.55,8,"url(#metal)",2)
    b+=rect(x+w*.22,y+h*.47,w*.56,16,"url(#steel)",3)
    b+=line(f"M{x+5} {y+26}v{h*.32}",HIGHLIGHT,3.0)
    b+=line(f"M{x+4} {y+h-12}h{w-8}",INK,3)
    return b
def nitrous(kind):
    if kind=="endurance":
        b=group(bottle(21,18,34,87)+bottle(62,18,34,87),"rotate(18 64 64)")
        b+=path("M35 17V12h43v6","none",MUTED,5)
    elif kind=="rapid-refill":
        b=group(bottle(36,15,39,100),"rotate(20 54 64)")
        b+=path("M73 31q26-22 37 6t-9 32l-16 5","none","#d0dce2",5)
        b+=path("M99 42l12-5 6 7-10 8z","url(#steel)")
        b+=flange(89,74,8,8)
    elif kind=="sprint":
        b=group(bottle(36,15,55,104),"rotate(25 64 64)")
        b+=path("M73 18l9-11 12 4-3 17z","url(#steel)")
        b+=bolt(85,16,4)
    else:
        b=group(bottle(43,13,43,103),"rotate(29 64 64)")
        b+=path("M79 13l13-3 7 10-8 8z","url(#metal)")
    return b

def chassis(heavy):
    b=path("M30 16h68l18 22-12 67H24L12 38z","url(#deep)")
    b+=path("M34 25h58l14 17-13 52H35L22 42z","#18252d")
    for d in ["M30 16l4 9m64-9-6 9M24 105l11-11m69 11-11-11","M25 39h79M30 72h69"]:
        b+=line(d,HIGHLIGHT,5)
    b+=path("M34 28l59 65M92 28L35 93","none","url(#steel)",8 if heavy else 5)
    if heavy:
        b+=path("M18 49h92v11H18z","url(#accent)")
        b+=rect(44,79,42,16,"url(#metal)",3)
    else:b+=rect(46,46,34,16,"url(#metal)",3)
    return b
def bumper(heavy):
    b=path("M12 42q31-19 52-19t52 19l-6 43-16 17H34L18 85z","url(#steel)")
    b+=path("M25 49q40-17 78 0l-7 33H32z","url(#hole)")
    b+=path("M10 50l16-9 6 38h64l6-38 16 9-8 42H18z","url(#metal)")
    b+=line("M18 45q45-21 92 0",HIGHLIGHT,3)
    if heavy:
        b+=rect(22,62,84,14,"url(#accent)",3)
        b+=path("M30 50l22 31M98 50L77 81","none","url(#steel)",9)
    else:
        b+=rect(33,71,62,8,"url(#accent)",2)
        b+=line("M29 54h70",MUTED,4)
    for x in [26,102]:b+=bolt(x,86)
    return b
def shield(heavy):
    b=path("M18 35l18-16h58l20 15-8 59-20 14H42L21 94z","url(#steel)")
    b+=path("M30 42l12-11h45l14 10-6 44-15 10H47L32 84z","url(#deep)")
    if heavy:
        b+=path("M40 39l44-2 10 15-9 35-38 4-10-15z","url(#accent)")
        b+=rect(46,54,35,10,"url(#steel)",2)+rect(46,72,35,10,"url(#steel)",2)
    else:
        for x in [46,60,74,88]:
            b+=path(f"M{x} 42l-5 37h6l6-37z","url(#steel)")
    for x,y in [(28,35),(101,35),(31,91),(97,91)]:b+=bolt(x,y)
    return b
def cargo(advanced):
    if advanced:
        b=prism(21,43,85,58,10,-12,"url(#metal)")
        b+=rect(29,50,69,45,"url(#deep)",4)
        b+=rect(32,53,63,16,"url(#accent)",2)+rect(32,74,63,17,"url(#steel)",2)
        b+=rect(54,58,17,5,"#26333e",1)+rect(54,80,17,5,"#26333e",1)
        b+=line("M23 43h81m-75 55h65",HIGHLIGHT,2.5)
        b+=path("M43 32v-9h39v9","none","url(#steel)",5)
    else:
        b=prism(17,43,88,56,10,-10,"url(#metal)")
        b+=rect(24,50,73,41,"url(#deep)",5)
        b+=path("M31 57l59 27M90 57L31 84","none","url(#steel)",5)
        b+=path("M36 36v-9h53v9","none","url(#steel)",5)
        for x in [29,94]:b+=rect(x,49,7,14,"url(#accent)",2)
    return b

art={}
for k,a in [("street","#db7669"),("torque","#d9a354"),("high-rpm","#e15f4b"),("lightweight","#5dbac2")]:
    art["engine-"+k]=wrap(engine(k),a)
for k,a in [("quick-spool","#73bfc7"),("balanced","#8bc6d5"),("peak-boost","#d58254"),("midrange","#d8ae65")]:
    art["turbo-"+k]=wrap(turbo(k),a)
art["supercharger-roots"]=wrap(roots(),"#63a4c3")
for k,a in [("street","#6795bb"),("launch","#d09655"),("top-speed","#7cc4c9"),("track","#da7772")]:
    art["transmission-"+k]=wrap(gear(k),a)
for k in ["allround","grip","drift","drag","gravel","dirt","sand"]:
    art["tires-"+k]=wrap(tire(k),"#8ba6af")
for k,a in [("grip","#d85e59"),("drift","#bc83b7"),("balanced","#65a6d0"),("precision","#73c8bf"),("gravel","#b5c38c"),("dirt","#d6a760"),("sand","#d5bf86")]:
    art["suspension-"+k]=wrap(suspension(k),a)
for k,a in [("sprint","#d27e53"),("balanced","#4f9ac7"),("endurance","#6caeaa"),("rapid-refill","#7b9acc")]:
    art["nitrous-"+k]=wrap(nitrous(k),a)
for key,shape,col in [
    ("bm-chassis-reinforced",chassis(False),"#a1bbb9"),("bm-chassis-heavy",chassis(True),"#bb8966"),
    ("bm-bumper-reinforced",bumper(False),"#869fab"),("bm-bumper-heavy",bumper(True),"#c29a63"),
    ("bm-engine-shield",shield(False),"#a2b5b8"),("bm-engine-heavy",shield(True),"#739dbb"),
    ("bm-cargo-light",cargo(False),"#a3b9b3"),("bm-cargo-advanced",cargo(True),"#658fa8"),
]:
    art[key]=wrap(shape,col)
catalog=json.loads((ROOT/"data/upgrade_parts.json").read_text())
expected={row["id"].rsplit("-",1)[0] for row in catalog["parts"]}
assert expected==set(k for k in art if not k.startswith("bm-")), (expected-set(art),set(art)-expected)
assert len(art)==39
for key,svg in sorted(art.items()):
    (OUT/(key+".svg")).write_text(svg+"\n")
print(f"Authored {len(art)} original mechanical icons.")
