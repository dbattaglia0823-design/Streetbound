"""Editor art with draw-only fitted bounds. Eight paint finishes share a single freight model."""
from pathlib import Path
import random,sys,math
from math import cos,sin,tau,pi
import bpy
from mathutils import Vector
sys.path.insert(0,str(Path(__file__).resolve().parent))
from studio import reset,material,mesh,frame,solid,pipe,M
from coast import daylight
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'environment'))
import freight

def oak():
    reset()
    daylight()
    rng=random.Random(1159)
    material("Heartwood",(.125,.054,.016),0,.77)
    material("Bark",(.054,.022,.007),0,.85)
    colors=[(.012,.042,.003),(.027,.092,.006),(.062,.156,.009),(.129,.262,.015),
            (.196,.348,.016),(.297,.467,.033),(.456,.597,.063),(.57,.694,.081)]
    for i,c in enumerate(colors):material('Leaf'+str(i),c,0,.67)
    pipe("Oak bole",[(0,0,0,1.34),(.097,-.13,1.7,.93),(0,0,3.67,.71),(0,0,4.28,.59)],.54,"Bark")
    pipe("Cut face",[(0,0,4.272),(0,0,4.288)],.277,"Heartwood")
    for i in range(12):
        a=i*tau/12+rng.uniform(-.115,.115)
        vec=Vector((cos(a),sin(a),0))
        rise=Vector((0,0,1))
        joint=vec*rng.uniform(1.19,1.72)+rise*4.12
        end=vec*rng.uniform(3.62,4.7)+rise*rng.uniform(4.2,5.02)
        pipe('Bough',[(0,0,3.2,.96),(*joint,.51),(*end,.2)],.34,"Bark")
        pipe('Cambium',[(0,0,3.48,.86),(*(joint+rise*.133),.61),(*(end+rise*.06),.13)],.055,'Heartwood')
        vertices,faces,shades=[],[],[]
        for j in range(7):
            angle=a+(-1 if j%2 else 1)*rng.uniform(.15,.98)
            f=j/7
            pos=end.lerp(joint,f)
            tip=pos+Vector((cos(angle),sin(angle),rng.uniform(.05,.49)))*rng.uniform(.73,1.22)
            if j>=5:tip-=vec*.82
            pipe("Crook",[(*pos,1),(*tip,.25)],.082,"Bark")
            for n in range(5):
                b=n*2.4+j
                center=tip+Vector((cos(b)*.395,sin(b)*.395,rng.uniform(-.18,.28)))
                for k in range(26):
                    m=math.sqrt((k+.5)/26)
                    angle=k*2.4
                    cluster=center+Vector((cos(angle)*m*.49,sin(angle)*m*.49,.46*(1-m*m)))
                    tone=round(4.7*(1-m)+rng.uniform(-1.25,1.25)+f*2.54)
                    for l in range(3):
                        head=angle+tau*l/3+rng.uniform(-.39,.39)
                        v=Vector((cos(head),sin(head),rng.uniform(-.54,.36)))*rng.uniform(.235,.417)
                        w=Vector((-v.y,v.x,0))
                        start=len(vertices)
                        shape=[(0,0),(.269,.215),(.389,.151),(.59,.276),(.672,.18),(.81,.206),(1,0)]
                        contour=shape+[(x,-y) for x,y in reversed(shape[1:-1])]
                        vertices.append(cluster+v*.54+rise*.041)
                        for x,y in contour:vertices.append(cluster+x*v+y*w)
                        for t in range(len(contour)):
                            faces.append((start,start+1+(t+1)%len(contour),start+1+t))
                            shades.append(max(0,min(7,tone+l-1)))
        obj=mesh('Lobed leaves',vertices,faces,'Leaf0',smooth=False)
        for j in range(1,8):obj.data.materials.append(M['Leaf'+str(j)])
        obj.data.polygons.foreach_set("material_index",shades)
    bpy.context.scene.cycles.samples=20

class Yard:
    @staticmethod
    def box(name,loc,dims,mat,edge=.008,rot=(0,0,0),form=''):
        if name=='Pressed rib':
            dims=(.136,dims[1],.117)
            edge=.034
        return solid(name,loc,dims,mat,edge,rot,24 if form=='round' else 0)

def box():
    reset()
    material("Cobalt",(.027,.094,.271),.42,.39)
    material("Automotive",(.016,.053,.16),.5,.284)
    material("Zinc",(.124,.132,.159),.73,.32)
    material("Tar",(.004,.006,.009),.09,.68)
    material("Chrome",(.525,.532,.538),.87,.22)
    material("Slate",(.113,.146,.173),.66,.36)
    material("Oxide",(.187,.059,.017),.38,.55)
    freight.container(Yard(),6.058,2.438)
    rng=random.Random(407)
    for i in range(21):
        x=(i-10)*.267-.04
        for s in (-1,1):
            solid('Seam',(x+s*.118,0,2.498),(.009,2.022,.008),'Automotive',.002)
            for k in range(2):
                y=s*rng.uniform(.61,.962)
                solid('Patina',(x+rng.uniform(-.034,.034),y,2.574),(.01,rng.uniform(.012,.094),.004),'Oxide',.001)
    for s in (-1,1):
        solid('Roof reveal',(0,s*1.031,2.511),(5.71,.052,.046),'Tar',.008)
        for j in range(36):
            solid('Rivet',((j-17.5)*.158,s*1.131,2.59),(.029,.028,.014),'Zinc',.006)
    for lamp in bpy.context.scene.objects:
        if lamp.type=='LIGHT':
            lamp.location*=2
            lamp.location.z+=2.4
            lamp.data.energy*=1.74
            lamp.rotation_euler=(Vector((0,0,1.7))-lamp.location).to_track_quat('-Z','Y').to_euler()

if __name__=='__main__':
    out=Path(sys.argv[sys.argv.index("--")+1]).resolve()
    out.mkdir(parents=True,exist_ok=True)
    oak()
    frame(out,'oak',(0,0,1),roll=pi,size=672,save=True,margin=1.04)
    frame(out,'oak-model',(1,-1,.66),size=360)
    box()
    finishes=dict(blue=(.025,.101,.32),green=(.033,.14,.029),red=(.42,.026,.019),orange=(.684,.134,.009),
                  grey=(.246,.232,.212),white=(.71,.69,.633),yellow=(.8,.452,.007),purple=(.267,.023,.253))
    for key,color in finishes.items():
        for name,f in [('Cobalt',1),('Automotive',.445)]:
            node=M[name].node_tree.nodes.get("Principled BSDF")
            node.inputs["Base Color"].default_value=tuple(c*f for c in color)+(1,)
        frame(out,'iso-'+key,(0,0,1),roll=pi,size=640,save=key=='blue',margin=1.031)
        if key=='blue':frame(out,'iso-model',(1,-1.8,.94),size=384)
