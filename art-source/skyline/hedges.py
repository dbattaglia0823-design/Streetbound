"""Two existing shrub identities with cupped leaf pairs and five-petalled blooms."""
from pathlib import Path
import bpy,random,sys,math
from mathutils import Vector
from math import tau,cos,sin,sqrt
sys.path.insert(0,str(Path(__file__).resolve().parent))
from studio import material,mesh,reset,pipe,cyl,M,frame
from coast import daylight


def hedge(flowers):
    reset()
    daylight()
    randomizer=random.Random(9273 if flowers else 329)
    uniform=randomizer.uniform
    palette=[(.002,.006,.0004),(.002,.017,.0003),(.009,.046,.001),(.021,.089,.002),
             (.056,.167,.003),(.122,.26,.005),(.209,.432,.009),(.356,.566,.023)]
    for i,c in enumerate(palette):
        label='Leaf'+str(i)
        material(label,c,.01,.634)
        tree=M[label].node_tree
        bs=tree.nodes.get('Principled BSDF')
        bs.inputs['Specular IOR Level'].default_value=.14
        ao=tree.nodes.new('ShaderNodeAmbientOcclusion')
        ao.inputs['Distance'].default_value=.118
        ao.inputs['Color'].default_value=(*c,1)
        ao.samples=5
        tree.links.new(ao.outputs['Color'],bs.inputs['Base Color'])
    material('Twigs',(.124,.049,.016),0,.727)
    material('Rose',(.713,.026,.151),0,.518)
    material('Blush',(.934,.153,.315),0,.469)
    material('White',(.937,.821,.697),0,.537)
    material('Pollen',(.976,.552,.009),0,.426)
    up=Vector((0,0,1))
    branches=168 if flowers else 155
    # Distribute flower heads across the crown in plan. Sampling a fixed list of
    # branch indices in a spiral produced aligned streaks at driving scale.
    flower_rng=random.Random(7209)
    buds=[]
    for i in range(branches):
        phi=i*2.4
        r=sqrt((i+.2)/branches)
        z=sqrt(1-.905*r*r)
        if flowers:r*=.938+.086*sin(3*phi+.4)+.054*sin(8*phi)
        stem=Vector((r*cos(phi),r*sin(phi),.24+.793*z+uniform(-.084,.075)))
        mid=stem*.571-up*.074
        pipe('Branch',[(0,0,.011,1.34),(*mid,.66),(*stem,.151)],.015,'Twigs')
        points,faces,shades=[],[],[]
        for rank in range(3):
            base=stem-up*rank*.116
            for j in range(5):
                a=phi+j*tau/5+rank*2.78+uniform(-.172,.172)
                direction=Vector((cos(a),sin(a),uniform(-.232,.571)))
                axis=Vector((-sin(a),cos(a),uniform(-.183,.177)))
                length=uniform(.106,.211)*(1.09-.217*r) if flowers else uniform(.114,.221)
                idx=len(points)
                color=max(0,min(6,round(1.684*z+.864*cos(2*phi)+uniform(.08,4.26)-rank*.815)))
                for n in range(8):
                    f=n/7
                    centre=base+length*(direction*f+up*(.226*sin(f*math.pi)-.203*f*f))
                    spread=sin(f*math.pi)**.754
                    for side in [-1,-.047,.047,1]:
                        points.append(centre+length*((.243 if flowers else .254)*side*spread*axis-up*.186*abs(side)*spread))
                    if not n:continue
                    for m in range(3):
                        vi=idx+(n-1)*4+m
                        faces.append((vi,vi+4,vi+5,vi+1))
                        shades.append(min(7,color+(1 if m==1 else 0)+int(m==2 and n>3)))
        spray=mesh('Glossy pointed leaves',points,faces,'Leaf0',smooth=False)
        for n in range(1,8):spray.data.materials.append(M['Leaf'+str(n)])
        spray.data.polygons.foreach_set('material_index',shades)
        if flowers and r<.87:
            buds.append(stem)
    if flowers:
        spaced=[]
        flower_rng.shuffle(buds)
        for stem in buds:
            if any((stem.xy-other.xy).length<.244 for other in spaced):
                continue
            spaced.append(stem)
            flower(stem,flower_rng,up)
            if len(spaced)==21:break
    bpy.context.scene.cycles.samples=32


def flower(stem,rng,up):
    direction=rng.uniform(0,tau)
    scale=rng.uniform(.56,.913)
    offset=Vector((cos(direction),sin(direction),0))
    pos=stem+up*.163+offset*.025
    pipe('Flower stalk',[stem,pos],.007,'Twigs')
    tone=rng.choice(['White','Blush','Blush','Rose','Rose'])
    for j in range(5):
        a=direction+j*tau/5
        axis=Vector((cos(a),sin(a),rng.uniform(.117,.419)))*scale
        cross=Vector((-sin(a),cos(a),.035))*scale
        points=[pos+axis*.067-up*.011]
        for k in range(12):
            b=tau*k/12
            points.append(pos+axis*(.066+.065*cos(b))+cross*.049*sin(b)+up*.011*sin(b)**2)
        obj=mesh('Petal',points,[(0,k+1,(k+1)%12+1) for k in range(12)],tone)
        obj.modifiers.new('Petal thickness','SOLIDIFY').thickness=.002
    cyl('Anthers',pos+up*.022,.034*scale,.043,'Pollen',edge=.009,segments=18)


if __name__=='__main__':
    out=Path(sys.argv[sys.argv.index('--')+1]).resolve()
    out.mkdir(exist_ok=True,parents=True)
    for flowers,key in enumerate(['bush2','bush4']):
        hedge(flowers)
        frame(out,key,(0,0,1),roll=math.pi,size=432,margin=1.051,save=True)
        frame(out,key+'-model',(1,-1.32,.832),size=384)
