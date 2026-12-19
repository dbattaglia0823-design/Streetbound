"""Bay laurel and the two existing Morrow Coast planting beds, in metres."""
import bpy,random,sys,math
from pathlib import Path
from math import pi,sin,cos,tau
from mathutils import Vector
sys.path.insert(0,str(Path(__file__).resolve().parent))
from studio import reset,material,solid,mesh,cyl,pipe,ring,frame,M
from coast import daylight

def palette():
    reset()
    daylight()
    material('Wet bark',(.054,.028,.012),0,.87)
    material('Limestone',(.577,.531,.414),0,.82)
    material('Coping',(.739,.669,.51),0,.651)
    material('Loam',(.078,.045,.028),0,.96)
    material('Mulch',(.187,.115,.055),0,.9)
    material('Stone reveal',(.227,.217,.181),0,.82)
    for i,c in enumerate([(.01,.034,.009),(.02,.066,.014),(.038,.113,.022),(.067,.178,.026),
                          (.114,.266,.039),(.201,.35,.055),(.296,.457,.093)]):
        material('Bay '+str(i),c,.015,.427,.08)

def shrub(rng,key,center,radius,tree=False):
    origin=Vector(center)
    up=Vector((0,0,1))
    if tree:
        pipe('Fluted bole',[(0,0,0,1.41),(.082,-.056,1.291,.96),(-.119,.071,2.625,.81),(.04,-.179,4.08,.59),(.23,.14,5.28,.25)],.278,'Wet bark')
    for limb in range(19 if tree else 9):
        verts,faces,shades=[],[],[]
        angle=limb*2.396+rng.uniform(-.129,.129)
        a=Vector((cos(angle),sin(angle),0))
        height=limb/(19 if tree else 9)
        pivot=origin+up*(2.021+2.51*height if tree else .06)
        end=origin+(a*(.826-.62*height)+up*(.38+.683*height))*radius
        if tree:end.z+=2.367
        joint=pivot.lerp(end,.646)-up*radius*.104
        pipe(key+' limb',[(*pivot,1.1),(*joint,.59),(*end,.143)],.043*radius,'Wet bark')
        for i in range(9 if tree else 7):
            phase=i*2.398+angle
            t=end+Vector((cos(phase),sin(phase),rng.uniform(-.41,.42)))*(.226*radius)
            pipe('Twig',[(*joint,.974),(*t,.18)],.014*radius,'Wet bark')
            for j in range(42 if tree else 21):
                f=(j+.33)/(42 if tree else 21)
                v=Vector((cos(j*2.4),sin(j*2.4),0))
                pos=t+radius*(v*.225*math.sqrt(f)+up*(.215*(1-f)+rng.uniform(-.036,.046)))
                for side in [-1,1,2]:
                    az=j*2.4+side*.984
                    x,y=cos(az),sin(az)
                    size=radius*rng.uniform(.085,.143)
                    axis=Vector((x,y,rng.uniform(-.54,.52)))*size
                    cross=Vector((-y,x,.122))*size*.244
                    idx=len(verts)
                    tip=pos+axis-up*size*.143
                    verts.extend([pos,pos+axis*.31+cross*.84,pos+axis*.68+cross,tip,
                                  pos+axis*.68-cross,pos+axis*.31-cross*.84,pos+axis*.49+up*size*.127])
                    c=round(1.08+height*1.34+(1-f)*2.813+1.13*sin(phase)+rng.uniform(-.94,.81))
                    for n in range(6):
                        faces.append((idx+n,idx+6,idx+(n+1)%6))
                        shades.append(max(0,min(6,c+(n%3==0))))
        spray=mesh(key+' lanceolate leaves',verts,faces,'Bay 0',smooth=False)
        for i in range(1,7):spray.data.materials.append(M['Bay '+str(i)])
        spray.data.polygons.foreach_set('material_index',shades)

def bed(rng,round_bed):
    if round_bed:
        cyl('Plinth',(0,0,.206),1.763,.412,'Limestone',edge=.042,segments=96)
        cyl('Lip',(0,0,.453),1.79,.107,'Coping',edge=.022,segments=96)
        cyl('Soil',(0,0,.514),1.409,.012,'Loam',segments=96)
        for radius in [1.459,1.701]:ring('Rebate',(0,0,.513),radius,.012,'Stone reveal')
        for j in range(16):
            a=j*tau/16
            pipe('Joint',[(r*cos(a),r*sin(a),.507) for r in [1.42,1.774]],.013,'Stone reveal')
        positions=[(-.612,.396,.628),(.555,.326,.676),(-.031,-.627,.594)]
    else:
        solid('Plinth',(0,0,.234),(8,2.4,.468),'Limestone',.115)
        solid('Soil',(0,0,.47),(7.54,1.951,.036),'Loam',.016)
        for s in [-1,1]:
            for j in range(6):
                solid('Coping stone',((j-2.5)*1.241,s*1.062,.49),(1.221,.267,.154),'Coping',.024)
            solid('End cap',(s*3.861,0,.489),(.263,2.389,.156),'Coping',.023)
        positions=[(-2.481,.085,.787),(-.738,-.154,.715),(.751,.061,.778),(2.464,-.112,.723)]
    for j in range(377):
        if round_bed:
            r=1.326*math.sqrt(rng.random())
            x,y=r*cos(j*2.4),r*sin(j*2.4)
        else:x,y=rng.uniform(-3.58,3.58),rng.uniform(-.841,.841)
        solid('Bark chips',(x,y,.519),(.125,.044,.024),'Mulch',0,(.218,.149,j*2.31))
    for x,y,r in positions:shrub(rng,'Topiary',(x,y,.519),r)

if __name__=='__main__':
    out=Path(sys.argv[sys.argv.index('--')+1]).resolve()
    out.mkdir(exist_ok=True,parents=True)
    for i,key in enumerate(['laurel','planter','garden']):
        palette()
        rng=random.Random(2147+i)
        if i==0:shrub(rng,'Laurel',(0,0,0),2.995,True)
        else:bed(rng,i==1)
        bpy.context.scene.cycles.samples=23
        frame(out,key,(0,0,1),roll=pi,size=[512,320,480][i],save=True,margin=1.048)
        frame(out,key+'-model',(.44,-1,.605),size=352)
