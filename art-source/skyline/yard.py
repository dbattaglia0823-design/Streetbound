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
    material("Heartwood",(.32,.135,.038),0,.77)
    material("Bark",(.107,.042,.012),0,.85)
    colors=[(.004,.016,.001),(.012,.045,.002),(.033,.087,.002),(.08,.159,.006),
            (.103,.227,.007),(.172,.318,.016),(.257,.431,.036),(.367,.543,.046)]
    for i,c in enumerate(colors):material('Leaf'+str(i),c,0,.67)
    pipe("Oak bole",[(0,0,0,1.34),(.097,-.13,1.7,.93),(0,0,3.67,.71),(0,0,4.28,.59)],.54,"Bark")
    pipe("Cut face",[(0,0,4.272),(0,0,4.288)],.277,"Heartwood")
    angles=[.23,1.78,2.61,4.12,5.17]
    for i in range(12):
        a=i*tau/12+rng.uniform(-.115,.115)
        vec=Vector((cos(a),sin(a),0))
        rise=Vector((0,0,1))
        joint=vec*rng.uniform(1.19,1.72)+rise*4.12
        end=vec*rng.uniform(3.48,4.7)+rise*rng.uniform(3.26,4.6)
        pipe('Bough',[(0,0,3.2,.96),(*joint,.51),(*end,.2)],.34,"Bark")
        pipe('Cambium',[(0,0,3.48,.86),(*(joint+rise*.133),.61),(*(end+rise*.06),.13)],.055,'Heartwood')
        vertices,faces,shades=[],[],[]
        for j in range(7):
            angle=a+(-1 if j%2 else 1)*rng.uniform(.15,.98)
            f=j/7
            pos=end.lerp(joint,f)
            tip=pos+Vector((cos(angle),sin(angle),rng.uniform(.05,.49)))*rng.uniform(.73,1.22)
            tip+=rise*(f*2.46+.33*cos(a*4.46))
            if j>=5:
                tip-=vec*(1.68 if i%3==0 else .52)
                tip+=Vector((-.21,.14,0))
            pipe("Crook",[(*pos,1),(*tip,.25)],.082,"Bark")
            for n in range(5):
                b=n*2.4+j
                center=tip+Vector((cos(b)*.37,sin(b)*.37,rng.uniform(-.18,.28)))
                for k in range(26):
                    m=math.sqrt((k+.5)/26)
                    angle=k*2.4
                    cluster=center+Vector((cos(angle)*m*.49,sin(angle)*m*.49,.46*(1-m*m)))
                    crown=f
                    radius=math.hypot(cluster.x,cluster.y)
                    theta=math.atan2(cluster.y,cluster.x)
                    ray,arm=min((abs(math.remainder(theta-a-.075*sin(2*radius+a),tau)),arm)
                                for arm,a in enumerate(angles))
                    if radius<.69 or (radius<(3.19,2.04,3.52,2.62,2.92)[arm] and ray*radius<.28+.12*cos(3*radius+arm)):
                        cluster.z=min(cluster.z,4.8-.11*radius)
                        crown=min(f,.24)
                    tone=round(3.6*(1-m)+rng.uniform(-1.29,1.12)+crown*2.96+.89*cos(i*3+j))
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
    # Grow five leader forks into the gaps above the lower crown. Open a
    # tapered channel on each side and leave some distal twigs under foliage.
    for i in range(5):
        a=angles[i]
        u=Vector((cos(a),sin(a),0))
        v=Vector((-sin(a),cos(a),0))
        z=Vector((0,0,1))
        knee=(.947+.219*cos(i))*u+v*.152*sin(a+2)+z*(5.79+.22*sin(a))
        fork=(2.067+.29*cos(i*2.7))*u-v*.249*cos(a)+z*(5.37+.295*cos(i))
        pts=[(0,0,5.46,1.56),(*knee,.98),(*fork,.64)]
        pipe("Exposed leader",pts,.144,"Bark")
        pipe("Bark ridge",[(x+.04,y-.03,h+r*.135,r) for x,y,h,r in pts],.024,"Heartwood")
        for side in [-1,1]:
            part=fork+u*.652+v*side*.591+z*.09
            end=part+u*.59+v*.25*side-z*.577
            pipe("Secondary fork",[(*fork,1),(*part,.667),(*end,.18)],.12,"Bark")
            pipe("Lichen",[(*(fork+z*.114),1),(*(part+z*.079),.57),(*(end+z*.022),.12)],.025,"Heartwood")
            pipe("Twig",[(*part,1),(*(part+v*side*.716-z*.353),.21)],.068,"Bark")
    pipe("Crown heart",[(0,0,4.1,1),(0,0,5.686,.84)],.362,"Bark")
    pipe("Heart grain",[(0,0,5.682),(0,0,5.71)],.236,"Heartwood")
    for o in bpy.context.scene.objects:
        if o.name.startswith('Lobed leaves'):
            o.scale.z=1.012
    bpy.context.scene.cycles.samples=24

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
    material("Zinc",(.178,.147,.124),.64,.39)
    material("Tar",(.004,.006,.009),.09,.68)
    material("Chrome",(.525,.532,.538),.87,.22)
    material("Slate",(.113,.146,.173),.66,.36)
    material("Oxide",(.187,.059,.017),.38,.55)
    # Worn powder coating with darker recesses at every corrugation.
    for key in ["Cobalt","Automotive","Zinc"]:
        tree=M[key].node_tree
        shader=tree.nodes.get('Principled BSDF')
        ao=tree.nodes.new('ShaderNodeAmbientOcclusion')
        ao.inputs['Distance'].default_value=.189
        ao.samples=5
        grime=tree.nodes.new('ShaderNodeTexNoise')
        grime.inputs['Scale'].default_value=12
        grime.inputs['Detail'].default_value=5
        mix=tree.nodes.new('ShaderNodeMath')
        mix.operation='MULTIPLY'
        tree.links.new(grime.outputs[0],mix.inputs[0])
        tree.links.new(ao.outputs[1],mix.inputs[1])
        ramp=tree.nodes.new('ShaderNodeValToRGB')
        ramp.color_ramp.elements[0].position=.19
        ramp.color_ramp.elements[0].color=(.13,.103,.086,1)
        ramp.color_ramp.elements[1].position=.62
        tree.links.new(mix.outputs[0],ramp.inputs[0])
        coat=tree.nodes.new('ShaderNodeMixRGB')
        coat.name='Paint'
        coat.blend_type='MULTIPLY'
        coat.inputs[0].default_value=.85
        coat.inputs[1].default_value=shader.inputs['Base Color'].default_value
        tree.links.new(ramp.outputs[0],coat.inputs[2])
        tree.links.new(coat.outputs[0],shader.inputs['Base Color'])
        shader.inputs['Roughness'].default_value=.48
    freight.container(Yard(),6.058,2.438)
    for x in (-2.9,2.9):
        for y in (-1.11,1.11):
            solid('Twistlock rebate',(x,y,2.597),(.131,.086,.016),'Tar',.007)
            for s in (-1,1):
                solid("Edge wear",(x+.09*s,y,2.594),(.018,.166,.012),"Oxide",.004)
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
            lamp.data.energy*=1.23
            lamp.rotation_euler=(Vector((0,0,1.7))-lamp.location).to_track_quat('-Z','Y').to_euler()

if __name__=='__main__':
    out=Path(sys.argv[sys.argv.index("--")+1]).resolve()
    out.mkdir(parents=True,exist_ok=True)
    oak()
    frame(out,'oak',(0,0,1),roll=pi,size=672,save=True,margin=1.04)
    frame(out,'oak-model',(1,-1,.66),size=360)
    if sys.argv[-1]!="oak":
        box()
        finishes=dict(blue=(.025,.101,.32),green=(.033,.14,.029),red=(.42,.026,.019),orange=(.684,.134,.009),
                      grey=(.246,.232,.212),white=(.71,.69,.633),yellow=(.8,.452,.007),purple=(.267,.023,.253))
        for key,color in finishes.items():
            for name,f in [('Cobalt',1),('Automotive',.445)]:
                node=M[name].node_tree.nodes.get("Paint")
                node.inputs[1].default_value=tuple(c*f for c in color)+(1,)
            frame(out,'iso-'+key,(0,0,1),roll=pi,size=640,save=key=='blue',margin=1.031)
            if key=='blue':frame(out,'iso-model',(1,-1.8,.94),size=384)
