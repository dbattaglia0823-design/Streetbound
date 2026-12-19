"""Model-specific surface studies. Reference coordinates measured from the game's own textures."""
from pathlib import Path
import sys,json
from math import sin,cos,tau,pi
sys.path.insert(0,str(Path(__file__).resolve().parent))
from studio import reset,material,mesh,pipe,solid,cyl,ring,frame,X,Y
from mathutils import Vector
import bpy

HERE=Path(__file__).resolve().parent
ROOT=HERE.parents[1]


def paint():
    material('Pearl',(.52,.546,.597),.42,.246,.51)
    material('Tint',(.004,.011,.021),.16,.32,.12)
    bpy.data.materials["Tint"].node_tree.nodes.get("Principled BSDF").inputs['Specular IOR Level'].default_value=.125
    material('Lens' ,(.68,.77,.893),.54,.125,.84)
    material('Chrome',(.77,.805,.866),.97,.154)
    material('Scarlet',(.62,.008,.006),.35,.16,.54)
    material('Graphite',(.028,.033,.043),.43,.34)


def loft(name,rows,m,level=2):
    # Stations run rear to front, with individual crown, belt and sill widths.
    pts=[]
    faces=[]
    for y,w,z,b,h,roof in rows:
        side=[(.89*w,z),(.97*w,z+.034),(w,b-.065),(w,b),(.985*w,b+.032),
              (roof*w,h-.046),(.91*roof*w,h-.012),(.52*roof*w,h)]
        loop=side+[(0,h+.007)]+[(-x,k) for x,k in reversed(side)]+[(0,z)]
        pts.extend((x,y,k) for x,k in loop)
    n=len(loop)
    for j in range(len(rows)-1):
        for i in range(n):
            a=j*n+i
            b=j*n+(i+1)%n
            faces.append((a,a+n,b+n,b))
    faces.extend([tuple(range(n)),tuple(reversed(range(len(pts)-n,len(pts))))])
    obj=mesh(name,pts,faces,m)
    mod=obj.modifiers.new('Surface continuity','SUBSURF')
    mod.levels=mod.render_levels=level
    return obj


def wells(shell,axles,radius):
    # Editable arch cutters stay with the shell in Blender.
    for y in axles:
        cutter=cyl("Wheel clearance",(0,y,radius-.035),radius,2.34,"Onyx",Y,edge=0,segments=64)
        cutter.display_type='WIRE'
        cutter.hide_render=True
        cutter.hide_set(True)
        mod=shell.modifiers.new('Wheel housing','BOOLEAN')
        mod.object=cutter
        mod.operation='DIFFERENCE'
        mod.solver='EXACT'
        for side in [-1,1]:
            pipe("Inner liner",[(side*.678,y+(radius-.012)*cos(t*pi/36),radius-.035+(radius-.012)*sin(t*pi/36)) for t in range(37)],.043,"Onyx")
        cyl("Axle",(0,y,radius-.035),.052,1.41,"Graphite",Y)
    mod=shell.modifiers.new("Arch return","BEVEL")
    mod.width=.009
    mod.segments=3

def running_gear(w,axles,r,commercial):
    for s in (-1,1):
        for y in axles:
            name=('front' if y>0 else 'rear')+('_L' if s<0 else '_R')
            origin=(s*(w-.11),y,r)
            pivot=bpy.data.objects.new('Mount.wheel_'+name,None)
            pivot.location=origin
            bpy.context.collection.objects.link(pivot)
            cyl('Radial '+name,origin,r,.221,'Tread',Y,.033,64)
            for scale,offset,depth,mat in [(.723,.004,.023,'Graphite'),(.582,.019,.021,'Cast'),(.18,.041,.055,'Chrome')]:
                cyl('Wheel '+name,(s*(w+offset),y,r),r*scale,depth,mat,Y)
            ring('Rim edge',(s*(w+.022),y,r),r*.68,.012,'Chrome',Y)
            for i in range(10):
                a=i*pi/5
                solid('Alloy spoke',(s*(w+.037),y+r*.38*cos(a),r+r*.38*sin(a)),
                      (.025,r*.56,.025),'Silver',.007,(a+.18,0,0))
            if commercial and y<0:
                continue
            for radius,thick,mat in [(r+.012,.037,'Onyx'),(r+.047,.024,'Pearl')]:
                pipe('Flared arch',[(s*(w+.006),y+radius*cos(t*pi/36),r+radius*sin(t*pi/36)) for t in range(37)],thick,mat)


def fascia(w,y,z):
    solid("Intake surround",(0,y,z),(w,.078,.238),"Onyx",.036)
    for i in range(5):
        solid("Grille slat",(0,y+.042,z+(i-2)*.042),(w*.91,.024,.014),"Graphite",.006)
    solid("Plate",(0,y+.058,z-.031),(.35,.022,.119),"Silver",.006)


def integra():
    entry=next(x for x in json.loads((ROOT/'data/player_vehicle_catalog.json').read_text())['vehicles'] if x['id']=='acura-integra')
    w,d,wb=entry['width_m'],entry['length_m'],entry['wheelbase_m']
    # Visible shoulder and width stations from the white 1.5T reference.
    outline=[(-.499,.27,.81),(-.492,.51,.879),(-.473,.655,.94),(-.412,.802,.991),
             (-.345,.854,.985),(-.282,.9,1.012),(-.198,.892,.978),(-.083,.878,.921),
             (.042,.88,.901),(.112,.902,.932),(.202,.92,.931),(.29,.918,.873),
             (.39,.875,.788),(.44,.857,.747),(.48,.75,.674),(.495,.51,.62),(.499,.29,.603)]
    shell=loft("Liftback body",[(y*d,m*w/2,.176,h-.175,h,.828) for y,m,h in outline],"Pearl")
    wells(shell,[-wb/2,wb/2],.375)
    glass=[(-2.081,.556,.991),(-2.023,.62,1.026),(-1.651,.693,1.236),
           (-1.181,.727,1.388),(-.691,.74,1.416),(-.32,.769,1.403),
           (.232,.805,1.149),(.621,.762,.975),(.728,.585,.929)]
    loft("Wraparound glazing",[(y,a,.79,.911,h,.843) for y,a,h in glass],"Tint")
    roof=[(-1.628,.449,1.249),(-1.574,.568,1.282),(-1.36,.608,1.375),(-.907,.618,1.441),
          (-.48,.63,1.442),(-.347,.576,1.416),(-.327,.398,1.412)]
    loft("Roof skin",[(y,x,h-.136,h-.091,h,.98) for y,x,h in roof],"Pearl")
    solid("Moonroof seal",(0,-.815,1.446),(.823,.456,.025),"Graphite",.01)
    solid("Moonroof",(0,-.815,1.461),(.783,.422,.013),"Tint",.005)
    solid("Fin",(0,-1.861,1.159),(.055,.144,.129),"Onyx",.022,(-.3,0,0))
    for s in (-1,1):
        pipe("A pillar and roof edge",[(s*x,y,z) for x,y,z in
             [(.763,.495,.943),(.707,.246,1.112),(.641,-.141,1.326),(.614,-.338,1.398),
              (.606,-.81,1.412),(.582,-1.34,1.355),(.573,-1.628,1.255),(.619,-1.951,1.044)]],.032,"Pearl")
        pipe("Waist moulding",[(s*x,y,z) for x,y,z in [(.739,.36,.944),(.763,-.393,.93),(.744,-1.199,.997),(.703,-1.612,1.068)]],.012,"Chrome")
        pipe("Window post",[(s*.737,-.71,.93),(s*.64,-.731,1.39)],.037,"Graphite")
        for y in (-.563,-1.384):
            solid("Pull",(s*.806,y,.907),(.048,.159,.033),"Pearl",.016)
        for y in (-.686,.333):
            pipe("Door reveal",[(s*.791,y,.855),(s*.803,y,.49),(s*.763,y-.06,.231)],.005,"Graphite")
        pipe("Sill",[(s*.769,-1.023,.188),(s*.795,0,.164),(s*.78,.992,.2)],.029,"Graphite")
        pipe("Hood shoulder",[(s*x,y,z) for x,y,z in [(.657,.615,.913),(.591,1.043,.925),(.431,1.721,.838),(.334,2.164,.713)]],.019,"Pearl")
        pipe("Hood shut line",[(s*x,y,z) for x,y,z in [(.706,.616,.902),(.645,1.509,.843),(.511,1.986,.77),(0,2.152,.708)]],.006,"Gunmetal")
        solid("Mirror arm",(s*.786,.204,.981),(.149,.061,.05),"Graphite",.016)
        solid("Black mirror",(s*.839,.181,1.018),(.137,.222,.09),"Onyx",.041,(0,0,s*.55))
        pipe("Lamp housing",[(s*x,y,z) for x,y,z in [(.755,1.77,.744),(.722,1.977,.738),(.403,2.216,.668)]],.061,"Onyx")
        pipe("Daytime blade",[(s*x,y,z) for x,y,z in [(.752,1.795,.791),(.712,1.978,.791),(.405,2.214,.719)]],.023,"Lens")
        pipe("Rear lens",[(s*x,y,z) for x,y,z in [(.778,-1.626,.921),(.728,-1.925,.945),(.61,-2.111,.916),(.433,-2.194,.903)]],.044,"Scarlet")
        cyl("Tailpipe",(s*.405,-2.254,.247),.064,.155,"Chrome",X)
        cyl("Tailpipe bore",(s*.405,-2.335,.247),.05,.011,"Onyx",X)
    solid("Rear valance",(0,-2.266,.296),(1.097,.208,.177),"Graphite",.065)
    for y in [-1.719,-1.79,-1.86,-1.93]:
        solid("Demister",(0,y,1.225+(y+1.719)*.535),(.975,.008,.006),"Graphite")
        pipe("Side blade",[(s*.66,2.13,.571),(s*.564,2.231,.348),(s*.631,2.11,.253)],.042,"Graphite")
        pipe("Front splitter",[(0,2.316,.164),(s*.355,2.298,.176),(s*.595,2.171,.186),(s*.755,1.958,.182)],.029,"Onyx")
        pipe("Deck seam",[(0,-2.285,.772),(s*.444,-2.245,.738),(s*.582,-2.146,.645)],.007,"Graphite")
        solid("Rear vent",(s*.602,-2.073,.525),(.142,.131,.217),"Gunmetal",.034,(0,0,s*.44))
        pipe("Rear skirt",[(0,-2.294,.234),(s*.462,-2.244,.222),(s*.721,-1.976,.244)],.06,"Graphite")
        for i in range(4):
            solid("Diode",(s*(.676-i*.067),2.029+i*.052,.756-.012*i),(.05,.065,.037),"Silver",.012)
        pipe("Screen seal",[(0,.713,.946),(s*.459,.693,.945),(s*.68,.595,.938),(s*.756,.424,.949)],.025,"Onyx")
    solid("Rear plate bed",(0,-2.348,.586),(.446,.055,.168),"Gunmetal",.025)
    solid("Number plate",(0,-2.382,.584),(.346,.022,.115),"Silver",.012)
    solid("Lower duct",(0,2.335,.276),(.825,.089,.148),"Onyx",.03)
    fascia(.969,2.316,.492)
    pipe("Grille crown",[(-.466,2.218,.679),(0,2.319,.646),(.466,2.218,.679)],.042,"Graphite")
    pipe("Rear lip",[(-.552,-2.199,.934),(0,-2.297,.954),(.552,-2.199,.934)],.026,"Onyx")
    running_gear(.814,[-wb/2,wb/2],.34,False)


def box_truck():
    # Commercial study in nominal metres. There is no stock wheelbase for slot 9.
    cab=loft('Cab shell',[(y,x,.389,h-.264,h,.832) for y,x,h in [
        (.973,.844,1.359),(1,.925,1.488),(1.46,.944,1.523),(2.276,.93,1.449),
        (2.703,.878,1.348),(2.891,.762,1.228),(2.95,.486,1.212)]],"Pearl")
    wells(cab,[2.292],.451)
    loft("Windshield",[(y,x,1.231,1.428,h,.938) for y,x,h in
         [(1.04,.785,2.187),(1.17,.844,2.205),(1.68,.857,2.186),(1.968,.852,1.957),
          (2.198,.837,1.58),(2.255,.721,1.455)]],"Tint")
    solid("Stamped roof",(0,1.314,2.177),(1.651,.826,.157),"Pearl",.071)
    for i in (-2,-1,0,1,2):
        x=i*.319
        solid("Roof marker",(x,1.596,2.269),(.073,.123,.045),"Gold",.018)
        if i%2:
            solid("Roof swage",(x,1.233,2.261),(.039,.48,.028),"Pearl")
            solid("Hood flute",(x,2.548,1.405),(.039,.448,.054),"Pearl",.018,(-.225,0,0))
    for s in (-1,1):
        pipe("Cab pillar",[(s*.81,1.08,1.338),(s*.81,1.089,2.176),(s*.819,1.65,2.19),
             (s*.85,1.905,1.957),(s*.898,2.24,1.432)],.046,"Pearl")
        for z in (1.49,1.82):
            pipe("Truck mirror arm",[(s*.831,1.858,z),(s*1.061,1.763,z)],.03,"Graphite")
        solid("Mirror shell",(s*1.139,1.751,1.666),(.214,.231,.538),"Graphite",.053,(0,0,.122*s))
        solid("Mirror",(s*1.14,1.646,1.674),(.164,.037,.464),"Silver",.017)
        solid("Door handle",(s*.949,1.276,1.258),(.04,.215,.052),"Onyx")
        solid("Headlamp",(s*.715,2.751,1.177),(.31,.248,.206),"Lens",.053,(0,0,-.385*s))
        solid("Indicator",(s*.807,2.686,1.204),(.079,.155,.126),"Gold",.027)
        pipe('Cargo door seal',[(s*.965,-2.993,.911),(s*.965,-2.993,3.022),(0,-2.993,3.022)],.017,'Onyx')
        solid("Handle",(s*.327,-3.047,1.489),(.24,.057,.043),"Graphite")
        solid("Step",(s*.837,1.445,.373),(.312,.66,.066),"Silver")
        for j in range(3):
            solid("Hinge",(s*.932,-3,1.234+j*.674),(.151,.066,.084),"Gunmetal")
        for j in range(5):
            solid("Side seam",(s*1.021,.319-.61*j,1.982),(.015,.019,2.149),"Cast")
    solid("Underrun bar",(0,-2.927,.414),(2.024,.145,.127),"Gunmetal")
    for s in (-1,1):solid("Crossmember",(s*.65,-2.862,.595),(.083,.086,.437),"Gunmetal")
    fascia(1.114,2.936,.964)
    solid("Bumper",(0,2.883,.522),(1.844,.201,.244),"Gunmetal",.068)
    solid("Frame",(0,-.537,.61),(1.63,4.78,.292),"Graphite")
    solid("Dry box",(0,-.986,1.953),(2.038,3.915,2.32),"Pearl",.046)
    for s in (-1,1):
        solid("Corner extrusion",(s*1.008,-.99,3.105),(.055,3.944,.067),"Silver")
        solid("Side sill",(s*1.014,-.986,.844),(.06,3.933,.108),"Silver")
        for y in (-2.932,.953):
            solid("Pillar",(s*1.006,y,1.972),(.063,.075,2.297),"Silver")
        for j in range(5):
            solid("Reflector",(s*1.048,-2.77+j*.84,.852),(.016,.31,.051),"Scarlet")
        solid("Rear door",(s*.487,-2.956,1.961),(.948,.065,2.153),"Cast")
        cyl("Latch rod",(s*.231,-3.016,1.96),.025,2.034,"Silver")
        solid("Rear light",(s*.801,-2.931,3.128),(.171,.062,.052),"Gold")
        solid("Brake light",(s*.889,-2.994,.86),(.202,.075,.135),"Red")
    for i in range(7):
        y=-2.889+i*.626
        solid("Roof strip",(0,y,3.119),(1.973,.019,.011),"Silver")
        for j in range(12):
            cyl("Rivet",((j-5.5)*.162,y,3.129),.011,.011,"Cast",segments=8)
    running_gear(.917,[-1.989,2.292],.416,True)


if __name__=="__main__":
    out=Path(sys.argv[sys.argv.index("--")+1]).resolve()
    out.mkdir(parents=True,exist_ok=True)
    for key,make in [('acura-integra',integra),('traffic-09',box_truck)]:
        reset()
        paint()
        make()
        from coast import daylight
        daylight()
        bpy.context.scene.cycles.samples=36
        mounts={o.name[6:]:list(o.location) for o in bpy.context.scene.objects if o.name.startswith("Mount.")}
        assert len(mounts)==4
        print("SOCKETS",key,json.dumps(mounts))
        for view,look in [('top',(0,0,1)),('front',(0,1,0)),('rear',(0,-1,0)),('side',(1,0,0)),('quarter',(1,1.55,.94))]:
            frame(out,key+'-'+view,look,roll=pi if view=="top" and key=="traffic-09" else 0,size=576 if view=='top' else 320,save=view=='top')
