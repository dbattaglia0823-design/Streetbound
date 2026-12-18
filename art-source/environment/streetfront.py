"""Modular street elevations, glazed lanterns, terraces and slate roofs in metres."""
from math import cos, sin, pi, tau, atan, hypot


def lettering(yard,text,x,y,z,width,mat,front=False):
    import bpy
    font=bpy.data.curves.new(text,"FONT")
    font.body=text
    font.align_x=font.align_y="CENTER"
    font.extrude=.014
    font.bevel_depth=.004
    sign=bpy.data.objects.new(text,font)
    bpy.context.collection.objects.link(sign)
    font.materials.append(bpy.data.materials[mat])
    sign.location=(x,y,z)
    bpy.context.view_layer.update()
    sign.scale=(min(width/sign.dimensions.x,.82),)*3
    if front:
        sign.rotation_euler.x=pi/2


def planter(yard,x,y,z,w):
    yard.box("Cedar trough",(x,y,z+.24),(w,.88,.48),"Timber")
    yard.box("Compost",(x,y,z+.49),(w-.1,.78,.04),"Dirt")
    for i in range(round(4*w)):
        rng=yard.rng
        yard.box("Foliage",(x+rng.uniform(-.42,.42)*w,y+rng.uniform(-.26,.26),z+rng.uniform(.64,.96)),
                 (.72,.68,rng.uniform(.58,1.1)),"Leaf"+str(i%4),form="leaf")


def lantern(yard,x,y,z,w,d,rise,metal):
    """Glazed pitched light with individual panes, ridge, flashing and bars."""
    b=yard.box
    b("Light well",(x,y,z+.13),(w,d,.26),"Tar")
    pitch=atan(2*rise/w)
    span=hypot(w*.5,rise)
    n=round(d/1.25)
    for s in (-1,1):
        rot=(0,s*pitch,0)
        for i in range(n):
            b("Roof pane",(x+s*w/4,y+d*((i+.5)/n-.5),z+.27+rise/2),
              (span,d/n,.09),"Sky" if (i+s)%4==0 else "Glass",.015,rot)
        for i in range(n+1):
            b("Rafter",(x+s*w/4,y+d*(i/n-.5),z+.36+rise/2),(span,.105,.14),metal,.014,rot)
        b("Glazing bar",(x+s*w/4,y,z+.35+rise/2),(.09,d,.11),metal,.012,rot)
        b("Sill",(x+s*w/2,y,z+.32),(.15,d+.2,.19),metal)
        for i in range(8):
            h=rise*(1-abs(i-3.5)/4)
            b("Gable glass",(x+w*(i-3.5)/8,y+s*(d/2-.045),z+.26+h/2),(w/8,.08,h),"Glass",0)
    b("Ridge",(x,y,z+.35+rise),(.23,d+.22,.24),metal)


def shell(yard,w,d,levels,wall,trim,home=False):
    b=yard.box
    h=levels*3.22
    b("Foundation",(0,0,.15),(w,d,.3),"Concrete")
    b("Masonry",(0,.48,h/2),(w-.68,d-1.76,h),wall)
    bays=round((w-1)/2.6)
    bay=(w-1)/bays
    for f in range(levels):
        z=f*3.22
        b("String course",(0,.48,z+.44),(w-.46,d-1.56,.19),trim)
        for side in (-1,1):
            for i in range(bays):
                x=bay*(i-(bays-1)/2)
                y=.48+side*(d/2-.88)
                door=f==0 and i==bays//2 and side<0
                a=bay*(.82 if not home and not f else .63)
                hh=2.5 if door else 1.97
                mid=z+2.85-hh/2
                b("Recess",(x,y,mid),(a+.2,.14,hh+.16),"Tar")
                b("Sash",(x,y+side*.085,mid),(a,.06,hh),"Sky" if (i+f)%3==0 else "Glass")
                b("Mullion",(x,y+side*.13,mid),(.072,.07,hh),trim)
                b("Transom",(x,y+side*.13,mid+.51),(a,.07,.075),trim)
                b("Lintel",(x,y+side*.08,z+2.96),(a+.36,.29,.15),trim)
                if not door:
                    b("Sill",(x,y+side*.09,mid-hh/2),(a+.31,.31,.14),trim)
            for i in range(4):
                y=(i-1.5)*(d-4)/4+.48
                b("Side reveal",(side*(w/2-.33),y,z+1.77),(.12,1.15,1.83),"Glass")
                b("Side sill",(side*(w/2-.27),y,z+.86),(.19,1.32,.16),trim)
    return h


def townhouse(yard,key,w,d):
    b=yard.box
    tall=key=="hawthorn"
    roof="Slate" if tall else "Tile"
    trim="Ivory" if tall else "Stone"
    z=shell(yard,w,d,3 if tall else 2,"Stucco" if tall else "Brick",trim,True)
    rise=2.85 if tall else 1.98
    pitch=atan(rise/3.94)
    length=hypot(3.94,rise)
    for s in (-1,1):
        for i in range(18):
            t=(i+.5)/18
            b("Overlapping slate" if tall else "Clay course",(s*t*3.94,.43,z+rise*(1-t)),
              (length/18+.05,16.96,.18),roof,.022,(0,s*pitch+.04*s,0))
        for i in range(12):
            t=(i+.5)/12
            h=rise*(1-t)
            for end in (-1,1):
                b("Gable",(s*t*3.94,.48+end*8.02,z+h/2),(.33,.13,h),"Brick" if not tall else "Stucco",0)
        for end in (-1,1):
            b("Barge board",(s*1.97,.43+end*8.5,z+rise/2),(length,.14,.29),trim,.018,(0,s*pitch,0))
        b("Gutter",(s*3.89,.43,z-.05),(.19,17,.24),"Zinc")
        if not tall:
            for i in range(48):
                b("Pan roll",(s*1.97,-7.9+i*.353,z+.1+rise/2),(length,.062,.061),"Brick",.018,(0,s*pitch,0))
    b("Ridge tiles",(0,.43,z+rise+.045),(.29,17.09,.27),roof)
    for x,y in ([(-2.41,5.76),(2.43,-3.98)] if tall else [(2.58,5.43)]):
        b("Stack",(x,y,z+1.28),(1.17,1.58,2.56),"Brick")
        b("Chimney cap",(x,y,z+2.56),(1.36,1.8,.19),"Stone")
        for dy in (-.36,.36):
            yard.disk("Pot",x,y+dy,z+2.9,.52,.59,"Tile")
            yard.disk("Bore",x,y+dy,z+3.205,.36,.025,"Tar")
    for x,y in ([(-2.55,-3.5),(2.55,2.1)] if tall else [(-2.2,1.63),(-2.2,-1.3)]):
        rot=(0,pitch*(1 if x>0 else -1),0)
        h=z+rise*(1-abs(x)/3.94)
        b("Rooflight curb",(x,y,h+.15),(1.91,2.42,.18),"Zinc",.025,rot)
        b("Rooflight",(x,y,h+.26),(1.58,2.15,.12),"Sky",.024,rot)
        b("Meeting rail",(x,y,h+.34),(1.69,.08,.06),trim,.01,rot)
    b("Portico",(0,-8.15,3.14),(3.45,1.61,.25),"Patina" if tall else "Slate")
    for s in (-1,1):
        yard.disk("Column",s*1.39,-8.62,1.66,.24,2.81,trim)
        planter(yard,s*2.84,-8.19,.3,1.44)


SHOPS={
    "arcade":("Stone","Patina","BOOKS"),
    "saffron":("Brick","Gold","SAFFRON"),
    "fern":("Stucco","Patina","FERN"),
    "studio":("Brick","Teal","STUDIO"),
    "lumen":("Slate","Gold","LUMEN"),
    "union":("Stucco","Teal","UNION MARKET"),
    "alder":("Brick","Ivory","ALDER COURT")
}


def streetfront(yard,key,w,d):
    wall,trim,sign=SHOPS[key]
    b=yard.box
    z=shell(yard,w,d,{"alder":5,"union":1,"lumen":4,"studio":4}.get(key,3),wall,trim)
    b("Roof membrane",(0,.44,z),(w-.21,d-1.12,.24),"Roofing")
    for i in range(int(w/1.22)-1):
        b("Standing seam",((i-(int(w/1.22)-2)/2)*1.22,.44,z+.132),(.032,d-1.45,.035),"Slate",0)
    yard.rim(0,.44,z+.38,w-.21,d-1.12,.31,.61,wall)
    yard.rim(0,.44,z+.73,w-.12,d-1.02,.39,.14,"Stone" if key!="lumen" else "Zinc")
    z+=.12
    b("Canopy",(0,-d/2+.83,3.08),(w-.36,1.61,.22),trim)
    b("Fascia",(0,-d/2+.11,3.39),(w-.4,.18,.77),"Tar")
    lettering(yard,sign,0,-d/2+.012,3.37,w-1,"Light",True)
    if key=="alder":
        for s in (-1,1):
            for f in range(1,5):
                b("Bay terrace",(s*6.58,-8.66,3.22*f),(5.4,1.58,.21),"Stone")
                yard.railing(s*6.58,-9.36,3.22*f,5.33)
            b("Stair head",(s*7.45,.86,z+1.41),(5.11,9.7,2.82),"Brick")
            b("Penthouse roof",(s*7.45,.86,z+2.89),(5.39,9.97,.21),"Gravel")
            yard.rim(s*7.45,.86,z+3.09,5.42,10,.19,.29,"Ivory")
            yard.air(s*7.45,3.74,z+3)
            yard.air(s*7.45,1.75,z+3)
            planter(yard,s*6.62,-6.37,z,5.5)
        lantern(yard,0,-1,z,7.2,8.34,1.78,"Patina")
        for i in range(12):
            b("Decking",(.0,4.22+i*.34,z+.064),(8.6,.32,.125),"Timber")
        for i in range(3):
            planter(yard,(i-1)*3,7.47,z+.13,2.67)
        for s in (-1,1):
            yard.disk("Cafe table",s*2,5.64,z+1,1.5,.14,"Ivory")
            yard.disk("Pedestal",s*2,5.64,z+.51,.22,.94,"Zinc")
        return
    yard.air(-w/2+2.19,d/2-1.86,z)
    for i in range(2):
        x=w/2-1.4-i*.94
        yard.disk("Flue",x,d/2-1.71,z+.41,.67,.86,"Zinc")
        yard.disk("Lid",x,d/2-1.71,z+.9,.81,.16,"Ivory")
    if key=="arcade":
        for x in (-1.92,1.92):
            lantern(yard,x,.18,z,3.22,9.06,1.16,"Patina")
        for i in range(2):
            planter(yard,(i-.5)*3.83,-5.77,z,3.56)
    elif key=="saffron":
        for i in range(27):
            b("Terrace board",(0,-5.73+i*.377,z+.08),(8.13,.36,.16),"Timber")
        for i,(x,y) in enumerate([(-1.92,2),(1.92,2),(0,-3.14)]):
            yard.disk("Cafe table",x,y,z+1.02,1.42,.13,"Pine")
            yard.disk("Umbrella pole",x,y,z+1.32,.11,2.63,"Zinc")
            for j in range(12):
                a=j*tau/12
                for t in range(6):
                    r=(t+.5)*.25
                    b("Canvas gore",(x+r*cos(a),y+r*sin(a),z+3.02-r*.35),
                      (.29,.54*r,.078),"Ivory" if j%2 else "Enamel",.012,(0,.34,a))
            yard.disk("Finial",x,y,z+3.04,.24,.16,"Gold")
        for s in (-1,1):
            for y in (-5.1,-2.96,-.88):
                planter(yard,s*3.36,y,z+.16,1.22)
    elif key=="fern":
        lantern(yard,-1.06,1.31,z,5.34,6.51,1.73,"Ivory")
        for y in (-5.72,-3.46):
            for x in (-1.92,1.92):
                planter(yard,x,y,z,3.5)
        for i in range(4):
            planter(yard,3.04,i*1.87-1.45,z,1.8)
    elif key=="studio":
        for i in range(3):
            y=3.48-i*3.73
            b("North light curb",(0,y,z+.36),(7.57,3.54,.72),"Patina")
            for s in (-1,1):
                b("Folded copper" if s<0 else "Glazing",(0,y+s*.88,z+1.23),(7.56,2.04,.13),
                  "Patina" if s<0 else "Sky",.016,(-s*.53,0,0))
                for j in range(9):
                    b("Rib",((j-4)*.93,y+s*.88,z+1.34),(.09,2.06,.13),"Zinc",.012,(-s*.53,0,0))
            b("Fold seam",(0,y,z+1.8),(7.75,.19,.2),"Ivory")
        yard.air(1.78,-5.92,z)
    elif key=="lumen":
        for i in range(3):
            b("Auditorium",(0,.3,z+.28+i*.48),(7.78-i,9.6-i,.55),"Slate" if i<2 else "Tar")
            yard.rim(0,.3,z+.55+i*.48,7.76-i,9.6-i,.12,.1,"Gold")
        for i in range(12):
            a=i*pi/6
            b("Sunburst",(1.57*cos(a),.4+1.57*sin(a),z+1.61),(1.61,.137,.11),"Amber",.03,(0,0,a))
        yard.disk("Medallion",0,.4,z+1.66,2.23,.15,"Gold")
        yard.disk("Inlay",0,.4,z+1.77,1.87,.12,"Enamel")
        b("Marquee",(0,-6.02,z+.54),(8.44,2.5,1.08),"Enamel")
        yard.rim(0,-6.02,z+1.12,8.39,2.44,.14,.13,"Gold")
        lettering(yard,"L U M E N",0,-6.02,z+1.11,7,"Light")
        for s in (-1,1):
            for i in range(17):
                yard.disk("Chaser",(i-8)*.45,-6.02+s*.84,z+1.14,.145,.13,"Light")
    elif key=="union":
        b("Plant enclosure",(-4.82,.96,z+1.08),(4.41,4.93,2.16),"Stucco")
        b("Plant roof",(-4.82,.96,z+2.2),(4.67,5.25,.19),"Gravel")
        yard.air(-4.82,1.82,z+2.31)
        lantern(yard,2.01,2.3,z,6.02,3.67,.94,"Zinc")
        for i in range(28):
            b("Awning",((i-13.5)*.55,-5.97,z+.53),(.55,2.98,.2),
              ("Patina","Ivory","Enamel","Ivory")[i%4],.027,(.25,0,0))
        b("Parapet sign",(0,-3.57,z+1.04),(12.5,2.35,.35),"Teal")
        yard.rim(0,-3.57,z+1.23,12.5,2.35,.12,.12,"Ivory")
        lettering(yard,"U N I O N   M A R K E T",0,-3.57,z+1.244,11.42,"Light")
