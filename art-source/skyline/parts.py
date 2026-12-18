"""Blender source assemblies for Streetbound's six existing inventory slots."""
from pathlib import Path
from math import sin,cos,pi,tau
import sys
sys.path.insert(0,str(Path(__file__).resolve().parent))
from studio import reset,solid,cyl,ring,pipe,frame,X,Y,object_for,mesh
import bpy


def fasteners(y,r,count,size=.006):
    for i in range(count):
        a=tau*i/count
        cyl("Hex bolt",(r*cos(a),y,r*sin(a)),size,size*1.21,"Silver",X,.0006,6)


def suspension():
    cyl("Damper",(0,0,-.083),.036,.206,"Gunmetal")
    cyl("Piston",(0,0,.096),.016,.204,"Silver")
    for i in range(18):
        ring("Thread",(0,0,-.17+.0044*i),.036,.00175,"Cast")
    for z,r,h,mat in [(-.183,.043,.026,"Gold"),(-.085,.055,.018,"Blue"),(-.065,.069,.019,"Gunmetal"),
                       (.173,.066,.022,"Gunmetal"),(.19,.043,.017,"Silver"),(.145,.025,.04,"Red")]:
        cyl("Spring seat",(0,0,z),r,h,mat)
    path=[(.056*cos(i*tau/64),.056*sin(i*tau/64),-.052+.211*i/416) for i in range(417)]
    pipe("Powder coated spring",path,.009,"Gold")
    for s in (-1,1):
        cyl("Eye stem",(0,0,s*.201),.017,.042,"Cast")
        for r,t,m in [(.028,.01,"Silver"),(.019,.007,"Onyx"),(.011,.003,"Cast")]:
            ring("Bushed eye",(0,0,s*.244),r,t,m,X)


def nitrous():
    cyl("Seamless bottle",(0,0,-.032),.097,.406,"Blue",edge=.047,segments=96)
    for r,z,h,m in [(.089,.139,.063,"Blue"),(.056,.168,.039,"Blue"),(.033,.195,.048,"Silver"),
                     (.027,.216,.035,"Gold"),(.016,.243,.038,"Cast"),(.051,.264,.015,"Red")]:
        cyl("Shoulder and regulator",(0,0,z),r,h,m,edge=.024)
    cyl("Printed sleeve",(0,0,-.035),.098,.175,"White",segments=96)
    for z in (-.129,.059):
        ring("Foil band",(0,0,z),.097,.003,"Silver")
    for i in range(8):
        a=i*pi/4
        cyl("Valve grip",(.048*cos(a),.048*sin(a),.265),.009,.017,"Red")
    cyl("Tap",(0,0,.223),.014,.171,"Gold",Y)
    cyl("Gauge",(-.071,0,.223),.036,.037,"Silver",X)
    cyl("Dial",(-.071,-.02,.223),.03,.006,"White",X)
    for i in range(9):
        a=i*pi/8
        solid("Gauge tick",(-.071+.023*cos(a),-.024,.223+.023*sin(a)),(.008,.003,.002),"Onyx",0,(0,-a,0))
    solid("Needle",(-.068,-.027,.229),(.003,.004,.035),"Red",.001,(0,.51,0))
    for i,c in enumerate('N2O'):
        a=(i-1)*.535
        f=bpy.data.curves.new(c,"FONT")
        f.body=c
        f.align_x=f.align_y="CENTER"
        f.size=.046 if i==1 else .078
        f.extrude=.0007
        object_for("Label "+c,f,"Onyx",(.1*sin(a),-.1*cos(a),-.052 if i==1 else -.035),(pi/2,0,a))


def tires():
    cyl("Inner tyre",(0,0,0),.335,.249,"Tread",X,.041,96)
    for side in (-1,1):
        ring("Shoulder",(0,.102*side,0),.299,.035,"Tread",X)
        ring("Bead",(0,.134*side,0),.253,.004,"Onyx",X)
    for j in range(5):
        cyl("Tread band",(0,(j-2)*.046,0),.342,.039,"Tread",X,.004,96)
    for i in range(48):
        a=tau*i/48
        for s in (-1,1):
            solid("Directional tread",(.342*cos(a),s*.092,.342*sin(a)),(.005,.073,.006),"Onyx",.001,(0,-a,0))
    cyl("Wheel well",(0,-.134,0),.234,.018,"Onyx",X)
    cyl("Drilled rotor",(0,-.145,0),.171,.014,"Cast",X)
    ring("Diamond cut rim",(0,-.158,0),.224,.012,"Silver",X)
    ring("Accent",(0,-.17,0),.208,.004,"Red",X)
    for i in range(30):
        a=i*tau/30
        cyl("Vent",(.145*cos(a),-.155,.145*sin(a)),.007,.006,"Onyx",X,0,10)
    solid("Caliper",(.142,-.16,0),(.061,.047,.161),"Red",.02)
    for i in range(5):
        a=i*tau/5+.17
        for s in (-1,1):
            pipe("Split spoke",[(r*cos(a+s*f),y,r*sin(a+s*f),scale) for r,y,f,scale in
                 [( .038,-.187,0,1.34),(.123,-.194,.109,1),(.222,-.165,.28,.64)]],.018,"Silver")
    cyl("Hub",(0,-.193,0),.063,.034,"Gunmetal",X)
    cyl("Cap",(0,-.212,0),.026,.012,"Red",X)
    fasteners(-.211,.046,5,.009)


def transmission():
    for y,r,h,m in [(-.248,.204,.051,"Silver"),(-.17,.187,.127,"Cast"),(-.073,.153,.105,"Cast"),
                    (.067,.128,.2,"Cast"),(.214,.095,.12,"Gunmetal"),(.32,.061,.125,"Silver")]:
        cyl("Case",(0,y,0),r,h,m,X,.018)
        ring("Casting flange",(0,y-h*.41,0),r,.009,"Silver",X)
        for i in range(12):
            a=i*tau/12
            solid("Case web",(r*cos(a),y,r*sin(a)),(.014,h,.014),"Silver",.002,(0,-a,0))
    cyl("Bell housing",(0,-.276,0),.17,.016,"Gunmetal",X)
    for r in (.161,.127,.094,.056):
        ring("Concentric rib",(0,-.289,0),r,.004,"Cast",X)
    cyl("Input shaft",(0,-.319,0),.028,.088,"Silver",X)
    fasteners(-.282,.187,16,.009)
    for i in range(18):
        a=i*tau/18
        solid("Spline",(.028*cos(a),-.342,.028*sin(a)),(.004,.047,.003),"Gunmetal",.0005,(0,-a,0))
    solid("Sump",(0,.045,-.128),(.211,.27,.055),"Gunmetal",.017)
    for i in range(3):
        cyl("Union",(.135,-.067+i*.074,.042),.018,.039,"Gold",Y)


def turbo():
    cyl("Exhaust scroll",(0,.058,0),.135,.114,"Gunmetal",X,.026)
    ring("Heat shield",(0,.089,0),.126,.014,"Silver",X)
    pipe("Volute",[(.116*cos(a),-.031,.116*sin(a),.49+.51*i/128)
                    for i in range(129) for a in [pi/2+tau*(1-i/128)]],.054,"Silver")
    cyl("Tangential outlet",(.099,-.031,.116),.053,.201,"Silver",Y,.009)
    for x in (.159,.194):
        ring("Coupler",(x,-.031,.116),.054,.006,"Cast",Y)
    cyl("Duct",(.202,-.031,.116),.042,.005,"Onyx",Y)
    cyl("Compressor",(0,-.07,0),.105,.081,"Cast",X,.011)
    cyl("Inlet",(0,-.12,0),.09,.023,"Onyx",X)
    ring("Anodised inlet",(0,-.131,0),.093,.012,"Violet",X)
    ring("Machined edge",(0,-.141,0),.099,.003,"Silver",X)
    for i in range(12):
        pts=[]
        for j in range(13):
            t=j/12
            r=.014+.072*t
            a=i*tau/12+.7*t
            for q in (0,1):
                pts.append((r*cos(a+.16*q),-.139-.022*q*(1-t*.63),r*sin(a+.16*q)))
        blade=mesh("Swept blade",pts,[(j,j+1,j+3,j+2) for j in range(0,24,2)],"Violet" if i%2 else "Silver")
        blade.modifiers.new("Blade thickness","SOLIDIFY").thickness=.002
    cyl("Shaft nut",(0,-.161,0),.019,.03,"Gold",X,.002,6)


def engine():
    solid("Crankcase",(0,0,0),(.406,.56,.328),"Gunmetal",.042)
    solid("Oil pan",(0,0,-.18),(.38,.49,.101),"Cast",.019)
    for side in (-1,1):
        rot=(0,side*.57,0)
        for x,z,w,h,m in [(.167,.117,.227,.206,"Cast"),(.199,.206,.238,.06,"Silver"),(.226,.256,.196,.078,"Red")]:
            solid("Cylinder bank",(side*x,0,z),(w,.627,h),m,.019,rot)
        for i in range(4):
            y=(i-1.5)*.139
            pipe("Intake runner",[(0,y,.271),(.051*side,y,.292),(.102*side,y,.282),(.172*side,y,.171)],.042,"Silver")
            pipe("Header",[(side*.247,y,.117),(side*.354,y,.079),(side*.374,y,-.042),(side*.326,y*.65,-.155)],.038,"Silver")
            cyl("Coil",(.251*side,y,.291),.023,.026,"Onyx",rot)
            for x in (.18,.306):
                cyl("Fastener",(side*x,y+.036,.301-(x-.215)*.63),.009,.013,"Silver",rot,.001,6)
        cyl("Collector",(side*.326,0,-.155),.054,.57,"Gunmetal",X)
        for i in range(3):
            solid("Finned cover",(side*(.206+i*.014),0,.319-i*.009),(.007,.491,.011),"Silver",.002,rot)
    solid("Plenum",(0,0,.312),(.153,.593,.107),"Gunmetal",.035)
    for x,z,r in [(0,-.081,.112),(-.178,.126,.074),(.178,.126,.074),(0,.298,.065)]:
        for y,scale,m in [(-.307,1,"Cast"),(-.334,.93,"Onyx"),(-.358,.69,"Silver"),(-.37,.39,"Gunmetal")]:
            cyl("Accessory pulley",(x,y,z),r*scale,.036,m,X)
        cyl("Bolt",(x,-.395,z),.018,.021,"Silver",X,.002,6)
    pipe("Belt",[(x,-.338,z) for x,z in [(-.107,-.121),(-.25,.086),(-.249,.159),(-.052,.339),(.054,.339),(.249,.159),(.25,.086),(.107,-.121),(.042,-.182),(-.042,-.182)]],.012,"Onyx",True)


from market import chassis,bumpers,protection,cargo

RECIPES={"chassis":(chassis,(.74,-1,1.85),.21),"bumpers":(bumpers,(.55,-1,.41),.18),
         "protection":(protection,(.68,-1,1.87),0),"cargo":(cargo,(.65,-1,.73),0),
         "tires":(tires,(.85,-1,.39),-.12),"turbo":(turbo,(.52,-1,.29),.1),
         "engine":(engine,(.94,-1,.81),0),"transmission":(transmission,(1,-.64,.48),-.14),
         "nitrous":(nitrous,(.17,-1,.27),.44),"suspension":(suspension,(.26,-1,.27),.45)}
args=sys.argv[sys.argv.index("--")+1:]
out=Path(args[0]).resolve()
out.mkdir(parents=True,exist_ok=True)
for key in args[1:] or RECIPES:
    reset()
    make,view,roll=RECIPES[key]
    make()
    frame(out,key,view,roll,save=True)
    frame(out,key+"-model",(-1,.7,.48),size=300)
