"""Meter-scale parts for the environment builder. +Y is the top of the sprite."""
from math import sin, cos, pi, tau
from random import Random

# Linear albedo, metallic, roughness, bump strength
SURFACES = {
    'Concrete': ((.39,.37,.33),0,.79,.42), 'Asphalt': ((.06,.059,.06),0,.86,.55),
    'Brick': ((.37,.114,.061),0,.76,.39), 'Stucco': ((.73,.65,.51),0,.74,.32),
    'Oxide': ((.25,.077,.028),.21,.78,.55), 'Rubber': ((.018,.021,.024),0,.79,.17),
    'Polymer': ((.047,.064,.072),0,.42,.05), 'Pine': ((.58,.334,.143),0,.66,.32),
    'Dirt': ((.23,.134,.073),0,.92,.55), 'Gravel': ((.24,.215,.19),0,.89,.64),
    'Sand': ((.68,.48,.26),0,.89,.36), 'Roofing': ((.115,.128,.136),.08,.79,.44),
    'Automotive': ((.021,.163,.226),.56,.22,.02), 'Chrome': ((.75,.77,.79),1,.15,0),
    'Carbon': ((.037,.048,.053),.32,.36,.18), 'Patina': ((.065,.207,.16),.42,.48,.28),
    'Cobalt': ((.047,.15,.41),.42,.31,.08), 'Pool': ((.022,.374,.47),.21,.15,.05),
}


class Yard:
    def __init__(self, piece, rim, air, lantern, seed):
        self.box, self.rim, self.air, self.lantern = piece, rim, air, lantern
        self.rng = Random(seed)

    def disk(self, name, x,y,z, diameter, height, mat, **kw):
        return self.box(name,(x,y,z),(diameter,diameter,height),mat,form="round",**kw)

    def pallet(self,x=0,y=0,z=0,w=1.2,d=1):
        b=self.box
        for i in (-1,0,1):
            b("Runner",(x+i*(w/2-.072),y,z+.017),(.144,d,.034),"Timber",.005)
            for j in (-1,0,1):
                b("Block",(x+i*(w/2-.072),y+j*(d/2-.07),z+.074),(.14,.14,.08),"Pine",.003)
        for i in range(7):
            v=y+(i-3)*d/7
            b("Slat",(x,v,z+.131),(w,d/7-.027,.034),"Pine" if i%3 else "Timber",.005)
            for j in (-1,0,1):
                self.disk("Nail",x+j*(w/2-.068),v,z+.149,.017,.004,"Slate")

    def cases(self,w,d,wrapped=False):
        b=self.box
        z=.15 if wrapped else 0
        if wrapped:
            self.pallet()
        for sx in (-1,1):
            for sy in (-1,1):
                a,c=w/2-.025,d/2-.025
                x,y=sx*w/4,sy*d/4
                h=.84 if wrapped else self.rng.choice([.68,.94,1.18])
                b("Case",(x,y,z+h/2),(a,c,h),"Timber",.012)
                for n in range(6):
                    b("Lid",(x+(n-2.5)*a/6,y,z+h),(a/6-.005,c,.025),
                      self.rng.choice(["Timber","Pine"]) if not wrapped else "Pine",.002)
                if not wrapped:
                    self.rim(x,y,h+.04,a,c,.075,.064,"Pine")
                    b("Brace",(x,y,h+.04),(a*1.1,.103,.046),"Pine",.004,(0,0,sx*sy*.67))
                    for i in (-1,1):
                        for j in (-1,1):
                            self.disk("Coach bolt",x+i*(a/2-.05),y+j*(c/2-.05),h+.074,.033,.009,"Tar")
                else:
                    b("Shipping label",(x+.08,y+.075,1.01),(.177,.12,.007),"Ivory")
                    for i in range(11):
                        b("Barcode",(x+.04+.008*i,y+.075,1.015),(.003,.07,.004),"Tar",0)
        if wrapped:
            for side in (-1,1):
                for sign in (-1,1):
                    b("Webbing",(side*.42,sign*.495,.55),(.04,.01,.96),"Teal")
                    b("Tie",(sign*.597,side*.34,.55),(.01,.04,.96),"Slate")
                b("Cross band",(0,side*.34,1.025),(w,.04,.01),"Slate")
                b("Strap",(side*.42,0,1.034),(.04,d,.01),"Teal")
                b("Buckle",(side*.42,.18,1.044),(.062,.078,.016),"Zinc")

    def wheel(self,x,y,z,r):
        for mat,offset,rad,width in [('Rubber',0,r,.16),('Zinc',.021,r*.59,.15),('Tar',.04,r*.28,.14)]:
            self.box("Wheel",(x,y+(offset if y>0 else -offset),z),(rad*2,rad*2,width),mat,
                     rotation=(pi/2,0,0),form="round")

    def machine(self,large):
        b=self.box
        if large:
            b("Chassis",(-.68,0,.48),(2.46,1.16,.55),"Gold",.14)
            b("Counterweight",(-1.55,0,.83),(.78,1.22,.88),"Gold",.29)
            for i in range(7):
                b("Cooling slot",(-1.58,(i-3)*.118,1.271),(.29,.057,.018),"Tar")
            b("Seat",(-.72,0,.95),(.65,.67,.29),"Rubber",.12)
            b("Seat back",(-1.016,0,1.29),(.16,.7,.68),"Rubber",.09)
            self.disk("Steering",-.14,0,1.38,.32,.06,"Polymer")
            for s in (-1,1):
                for x in (-1.36,.23):
                    self.wheel(x,s*.55,.314,.314)
                for x in (-1.08,.04):
                    b("ROPS",(x,s*.53,1.42),(.081,.083,1.56),"Slate")
                b("Mast",(.57,s*.4,1.26),(.19,.14,2.5),"Slate")
                b("Ram",(.407,s*.4,1.3),(.087,.087,2.25),"Chrome",form="round")
                b("Work lamp",(.22,s*.49,2.19),(.18,.14,.127),"Light")
            b("Carriage",(.637,0,.38),(.137,1.18,.5),"Tar")
            b("Header",(.57,0,2.47),(.2,.89,.124),"Tar")
            self.rim(-.52,0,2.19,1.36,1.19,.091,.113,"Gold")
            for i in range(7):
                b("Overhead guard",(-1+i*.16,0,2.19),(.082,1.03,.09),"Slate")
            self.disk("Beacon",-1.07,.46,2.31,.136,.15,"Amber")
        else:
            b("Hydraulics",(-.52,0,.31),(.42,.56,.44),"Gold",.094)
            self.disk("Pump",-.58,0,.592,.205,.22,"Zinc")
            b("Handle",(-.72,0,.93),(.064,.064,.87),"Slate",rotation=(0,-.34,0))
            self.rim(-.79,0,1.35,.21,.52,.047,.064,"Rubber")
            for s in (-1,1):
                self.wheel(-.58,s*.17,.113,.113)
                b("Guide",(-.415,s*.3,.34),(.278,.156,.27),"Gold")
        for s in (-1,1):
            x,y,l=(1.26,.34,1.36) if large else (.25,.26,1.295)
            b("Fork",(x,s*y,.115),(l,.15,.075),"Slate" if large else "Gold",.022)
            b("Heel",(x-l/2,s*y,.29),(.098,.15,.4),"Slate" if large else "Gold")
            if not large:
                b("Roller",(x+.5,s*y,.077),(.127,.098,.15),"Rubber")

    def tube(self,name,points,r,mat):
        """Mesh with a round section for a hose or cable following a 3D path."""
        import bpy
        curve=bpy.data.curves.new(name,"CURVE")
        curve.dimensions="3D"
        curve.bevel_depth=r
        curve.bevel_resolution=2
        curve.use_fill_caps=True
        line=curve.splines.new("POLY")
        line.points.add(len(points)-1)
        for point,xyz in zip(line.points,points):
            point.co=(*xyz,1)
        obj=bpy.data.objects.new(name,curve)
        bpy.context.collection.objects.link(obj)
        curve.materials.append(bpy.data.materials[mat])
        # Include these parts in the shared evaluated-mesh budget and bounds.
        bpy.context.view_layer.update()
        mesh=bpy.data.meshes.new_from_object(obj.evaluated_get(bpy.context.evaluated_depsgraph_get()))
        bpy.data.objects.remove(obj,do_unlink=True)
        obj=bpy.data.objects.new(name,mesh)
        bpy.context.collection.objects.link(obj)
        return obj

    def reel(self):
        self.disk("Timber base",0,0,.056,1.55,.11,"Timber")
        for i in range(11):
            self.disk("Wound cable",0,0,.15+i*.072,1.39,.071,"Rubber",bevel=.03)
        turns=[]
        for i in range(385):
            a=tau*i/64
            r=.244+.071*i/64
            turns.append((r*cos(a),r*sin(a),.945))
        self.tube("Six turns",turns,.034,"Polymer")
        for i in range(4):
            a=i*pi/2+.34
            self.box("Open flange",(.44*cos(a),.44*sin(a),1.032),(.61,.119,.095),"Pine",.009,(0,0,a))
            for r in (.29,.64):
                self.disk("Galvanized fixing",r*cos(a),r*sin(a),1.087,.055,.022,"Zinc")
            a+=.78
            if i%2==0:
                self.box("Ratchet strap",(.463*cos(a),.463*sin(a),.99),(.47,.066,.018),"Gold",.006,(0,0,a))
        self.tube("Steel hoop",[(.735*cos(i*tau/80),.735*sin(i*tau/80),1.032) for i in range(81)],.035,"Zinc")
        for mat,r,z,h in [("Timber",.46,.565,.91),("Pine",.48,1.049,.1),("Zinc",.32,1.104,.027),("Tar",.18,1.12,.016)]:
            self.disk("Arbor",0,0,z,r,h,mat)

    def dispenser(self,w,d):
        b=self.box
        b("Island",(0,0,.095),(w,d,.19),"Zinc",.09)
        b("Enclosure",(0,0,1.01),(.89,.49,1.87),"Ivory")
        b("Skirt",(0,0,.48),(.91,.5,.54),"Enamel")
        for s,color in ((-1,"Teal"),(1,"Gold")):
            b("Panel",(0,s*.248,1.44),(.79,.055,.62),"Tar")
            b("Display",(0,s*.284,1.49),(.52,.023,.23),"Sky")
            for i in range(4):
                b("Selection",((i-1.5)*.136,s*.285,1.26),(.112,.014,.056),color)
            hose=[(.41*s,.18,1.81),(.61*s,.24,1.8),(.71*s,.18,1.68),(.72*s,.06,.59)]
            hose.extend(((.63+.09*cos(i*pi/16))*s,.06-.23*i/16,.59-.24*sin(i*pi/16)) for i in range(17))
            self.tube("Retractor",hose+[(.55*s,-.18,1.35)],.033,"Rubber")
            b("Holster",(s*.493,-.11,1.27),(.11,.23,.41),"Polymer")
            b("Grade handle",(s*.574,-.113,1.51),(.146,.238,.42),color,.052,(-.2,0,0))
            self.tube("Spout",[(s*.576,-.06,1.65),(s*.576,.09,1.8),(s*.41,.12,1.81)],.037,"Chrome")
        b("Crown",(0,0,1.98),(.96,.58,.25),"Enamel")
        for s in (-1,1):
            b("Piping",(s*.4,0,2.108),(.036,.51,.015),"Gold")
        b("Fuel symbol",(-.06,0,2.111),(.247,.35,.022),"Ivory")
        b("Meter",(-.06,.061,2.125),(.166,.098,.012),"Enamel")
        b("Plinth",(-.06,-.175,2.114),(.331,.049,.016),"Ivory")
        self.tube("Icon hose",[(x,y,2.12) for x,y in [(.04,.004),(.115,-.026),(.124,-.118),(.183,-.123),(.218,-.075),(.218,.083),(.131,.168)]],.022,"Ivory")

    def cargo(self,key,w,d):
        b=self.box
        if key=="pallet":
            for i in range(4):
                self.pallet(z=i*.15)
        elif key in ("container","reefer"):
            from freight import container, reefer
            (container if key=="container" else reefer)(self,w,d)
        elif key=="reel":
            self.reel()
        elif key in ("hawthorn","kiln"):
            from streetfront import townhouse
            townhouse(self,key,w,d)
        elif key in ("freight","crates"):
            self.cases(w,d,key=="freight")
        elif key=="drums":
            for i,m in enumerate(["Gold","Slate","Patina","Enamel","Cobalt"]):
                x,y=(i-1)*.62 if i<3 else (i-3.5)*.62, .31 if i>=3 else -.31
                self.disk("Tank",x,y,.46,.592,.91,m)
                for z in (.04,.32,.62,.911):
                    self.disk("Crimp",x,y,z,.616,.036,"Zinc")
                self.disk("Lid",x,y,.93,.559,.021,m)
                self.disk("Bung",x+.184,y,.957,.079,.044,"Tar")
                self.disk("Plug",x+.184,y,.98,.054,.015,"Zinc")
                for j in range(25):
                    a=self.rng.uniform(0,tau)
                    self.disk("Oxidation",x+.26*cos(a),y+.26*sin(a),.944,self.rng.uniform(.008,.032),.005,"Oxide")
        elif key=="skip":
            b("Floor",(0,0,.17),(1.95,1.25,.15),"Oxide")
            self.rim(0,0,.795,1.964,1.28,.072,1.28,"Patina")
            self.rim(0,0,1.44,2,1.37,.075,.077,"Zinc")
            for s in (-1,1):
                b("Sleeve",(s*1.004,0,.92),(.09,.82,.17),"Patina")
                b("Hinge",(s*.48,.57,1.5),(.87,.081,.083),"Oxide")
                b("Cover",(s*.48,.26,1.531),(.936,.63,.083),"Patina")
                for j in range(5):
                    b("Pressing",(s*.48+(j-2)*.177,.26,1.59),(.071,.51,.056),"Patina")
                for x in (-.83,.83):
                    self.disk("Foot",x,s*.48,.081,.122,.16,"Rubber")
        elif key in ("jack","lift"):
            self.machine(key=="lift")
        elif key=="pump":
            self.dispenser(w,d)
        else:
            raise ValueError(key)

    def railing(self,x,y,z,w):
        for i in range(9):
            self.box("Upright",(x+w*(i/8-.5),y,z+.54),(.072,.07,1.08),"Zinc")
        self.box("Rail",(x,y,z+1.07),(w,.08,.073),"Ivory")

    def block(self,key,w,d):
        b=self.box
        if key not in ("flats","hotel","service"):
            from streetfront import streetfront
            return streetfront(self,key,w,d)
        z,trim={"flats":(17,"Patina"),"hotel":(12.5,"Gold"),"service":(5.5,"Enamel")}[key]
        b("Podium",(0,0,.23),(w,d,.46),"Concrete")
        b("Facade",(0,.35,z/2),(w-1,d-2.4,z),"Brick" if key=="flats" else "Stucco")
        for s in (-1,1):
            for f in range(round(z/3.3)):
                for i in range(int(w//2)-1):
                    x=2*i+2-w/2
                    b("Window",(x,.35+s*(d/2-1.18),1.97+3.16*f),(1.74,.12,2.27),"Glass" if i%3 else "Sky")
                if key=="flats" and f:
                    b("Balcony",(s*4.5,-12,3.16*f),(5,1.64,.16),"Concrete")
                    self.railing(s*4.5,-12.78,3.16*f,5)
            for i in range(1,int(d/2)-1):
                b("Pier",(s*(w/2-.45),i*2-d/2+.76,z/2),(.28,.34,z),"Ivory")
        for i in range(3):
            b("Step",(0,-d/2+.27+i*.42,.076+i*.15),(5,.52,.152),"Concrete")
        b("Entry",(0,-d/2+1.44,1.8),(3.26,.22,2.8),"Glass")
        b("Roof",(0,.32,z),(w,d-.78,.36),"Roofing")
        self.rim(0,.32,z+.37,w,d-.78,.28,.59,"Concrete")
        self.rim(0,.32,z+.69,w,d-.78,.32,.11,"Ivory")
        for i in range(1,int(w/2)):
            b("Roof seam",(i*2-w/2,.32,z+.2),(.044,d-1.35,.05),"Slate")
        if key=="flats":
            b("Lift house",(-4,7,z+1.8),(6,8,3.4),"Brick")
            self.rim(-4,7,z+3.58,6,8,.18,.26,"Ivory")
            self.lantern(-4,7,z+3.54,4,5,3)
            for i in range(3):
                self.air(4,9-2.34*i,z+.21)
            for j in range(2):
                b("Riser",(2+j*.41,4,z+.41),(.25,11,.25),"Zinc")
            for i in range(5):
                b("Planter",(-5.8+i*2.9,-7,z+.51),(2.7,2.38,.66),"Timber")
                for j in range(18):
                    b("Sedum",(-5.8+i*2.9+self.rng.uniform(-.97,.97),-7+self.rng.uniform(-.82,.82),z+.94),
                      (.74,.66,.52),"Leaf"+str(self.rng.randrange(4)),form="leaf")
            self.lantern(-3,-1,z+.24,6,2.8,4)
        if key=="hotel":
            b("Deck",(0,0,z+.245),(18,13,.12),"Timber")
            for i in range(36):
                b("Deck joint",(-8.75+.5*i,0,z+.316),(.032,13,.02),"Pine")
            self.rim(0,1,z+.52,14,5,.34,.51,"Ivory")
            b("Pool",(0,1,z+.59),(13.38,4.36,.15),"Pool")
            for i in range(9):
                x=(i-4)*1.78
                b("Lounger",(x,-4,z+.59),(.86,2,.38),"Ivory")
                b("Cushion",(x,-4.65,z+.85),(.78,.56,.24),"Teal",rotation=(-.33,0,0))
            for s in (-1,1):
                b("Penthouse",(s*12.3,0,z+1.64),(5.6,14,3),"Slate")
                self.rim(s*12.3,0,z+3.22,5.6,14,.21,.32,"Gold")
                self.lantern(s*12.3,-2,z+3.18,4,8,3)
                self.air(s*12.3,4,z+3.19)
                self.railing(s*4.4,6.3,z+.32,8.8)
        if key=="service":
            for i in range(3):
                x=6*i-6
                b("Roller door",(x,-6.58,2.35),(5,.17,4),"Slate")
                for j in range(14):
                    b("Lath",(x,-6.68,.53+j*.278),(4.89,.07,.24),"Zinc")
                self.lantern(x,0,z+.24,4.8,6,3)
                self.air(x,5,z+.21)
                for s in (-1,1):
                    b("Marker",(x+2.59*s,-6.73,2.4),(.134,.16,4.2),"Amber")
        y=-d/2+1.64
        b("Canopy",(0,y,z+1),(w*.73,3.18,.54),trim,.14)
        self.rim(0,y,z+1.31,w*.71,2.92,.082,.08,"Light")
        import bpy
        font=bpy.data.curves.new("Brand","FONT")
        font.body={"flats":"H A R B O R","hotel":"T E R R A C E","service":"V E C T O R   /   03"}[key]
        font.size=1.75
        font.align_x=font.align_y="CENTER"
        font.extrude=.034
        sign=bpy.data.objects.new("Roof sign",font)
        bpy.context.collection.objects.link(sign)
        sign.location=(0,y,z+1.32)
        sign.data.materials.append(bpy.data.materials["Tar" if key=="hotel" else "Light"])
