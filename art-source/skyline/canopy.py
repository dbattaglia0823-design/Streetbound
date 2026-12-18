"""Seeded replacements for the two shared fallback canopies. Branches remain editable."""
from pathlib import Path
import sys,random
from math import pi,sin,cos,tau
sys.path.insert(0,str(Path(__file__).resolve().parent))
from studio import reset,pipe,material,mesh,frame
from mathutils import Vector
from coast import daylight
import bpy


def grow(out,key,seed,spread,tones):
    reset()
    daylight()
    rng=random.Random(seed)
    material("Bark",(.141,.067,.022),0,.86)
    for i,c in enumerate(tones):
        material("Leaf"+str(i),c,0,.69)
    pipe("Trunk",[(0,0,0,1.2),(-.08,.06,1.22,.91),(.13,.02,2.51,.59),(0,0,4.43,.2)],.234,"Bark")
    for limb in range(16):
        angle=limb*2.4+rng.uniform(-.25,.25)
        axis=Vector((cos(angle),sin(angle),0))
        r=(2.31-limb*.112)*rng.uniform(.89,1.12)
        if seed==275:r=(2.17-limb*.077)*rng.uniform(.91,1.04)
        tip=axis*r+Vector((0,0,2.23+.156*limb+rng.uniform(-.2,.2)))
        joint=axis*r*.48+Vector((0,0,tip.z-.59))
        pipe("Branch",[(0,0,tip.z-1.24,1.16),(*joint,.85),(*tip,.29)],.1,"Bark")
        verts,faces,indices=[],[],[]
        for j in range(9):
            a=j*2.4+angle
            center=tip+Vector((cos(a)*.57,sin(a)*.57,rng.uniform(-.33,.31)))
            pipe("Branchlet",[(*joint,.97),(*center,.24)],.045,"Bark")
            for k in range(63):
                u=rng.uniform(-1,1)
                b=k*2.4
                q=(1-u*u)**.5
                point=center+Vector((cos(b)*q,sin(b)*q,u*.79))*rng.uniform(.31,.69)
                shade=max(0,min(4,round(1.55+u*1.53+rng.uniform(-.89,1.04)+limb/39)))
                for l in range(4):
                    heading=b+l*pi/2+rng.uniform(-.32,.32)
                    v=Vector((cos(heading),sin(heading),rng.uniform(-.49,.5)))*rng.uniform(.146,.275)
                    w=Vector((-v.y,v.x,.036))*spread
                    idx=len(verts)
                    verts.extend([point,point+v*.46+w,point+v+Vector((0,0,-.029)),point+v*.46-w,point+v*.56+Vector((0,0,.055))])
                    faces.extend([(idx+i,idx+(i+1)%4,idx+4) for i in range(4)])
                    indices.extend([shade]*4)
        obj=mesh("Leaf spray",verts,faces,"Leaf0",smooth=False)
        for j in range(1,5):
            obj.data.materials.append(bpy.data.materials["Leaf"+str(j)])
        obj.data.polygons.foreach_set("material_index",indices)
    bpy.context.scene.cycles.samples=18
    frame(out,key,(0,0,1),size=384,save=True,margin=1.055)
    frame(out,key+"-model",(1,-1,.42),size=300)


out=Path(sys.argv[sys.argv.index("--")+1]).resolve()
out.mkdir(parents=True,exist_ok=True)
grow(out,"tree_01",185,.39,[(.012,.045,.011),(.021,.091,.018),(.048,.17,.022),(.094,.265,.041),(.183,.355,.06)])
grow(out,"tree_02",275,.32,[(.017,.05,.025),(.032,.081,.022),(.059,.13,.036),(.105,.197,.045),(.22,.294,.064)])
