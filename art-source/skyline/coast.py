"""Replace the drawn coast boulder and mast-arm luminaire. Ground pivot is retained by Godot."""
from pathlib import Path
from math import sin,cos,tau
import sys,random
sys.path.insert(0,str(Path(__file__).resolve().parent))
from studio import reset,pipe,material,mesh,frame,cyl,solid,ring
import bpy,bmesh
from mathutils import Vector,noise

def daylight():
    # No keyed specular patch on art rotated separately for every placement.
    for lamp in bpy.context.scene.objects:
        if lamp.type=='LIGHT':
            lamp.location=lamp.location*2.2+Vector((0,0,6))
            lamp.rotation_euler=(Vector((0,0,2))-lamp.location).to_track_quat('-Z','Y').to_euler()
            lamp.data.energy*=1.45
            lamp.data.size=6
            lamp.data.size_y=5
    bpy.context.scene.world.color=(.61,.645,.68)

def rock():
    rng=random.Random(371)
    for i,c in enumerate([(.22,.218,.196),(.31,.312,.277),(.41,.398,.352),(.47,.456,.415),(.55,.54,.48)]):
        material('Shale'+str(i),c,0,.88)
    bm=bmesh.new()
    bmesh.ops.create_icosphere(bm,subdivisions=4,radius=1)
    for v in bm.verts:
        p=v.co.copy()
        j=noise.fractal(p*2,1.1,2.15,4,noise_basis='PERLIN_ORIGINAL')
        p*=1+j*.18+rng.uniform(-.025,.025)
        p.z=min(.71+p.x*.08,p.z)+j*.115
        p.x=max(-.91,min(.91,p.x))
        v.co=(p.x*1.759,p.y*1.26,max(-.25,p.z)*1.2)
    bm.normal_update()
    bm.verts.index_update()
    pts=[tuple(v.co) for v in bm.verts]
    faces=[[v.index for v in f.verts] for f in bm.faces]
    colors=[min(4,max(0,round(1.21+f.calc_center_median().z*2.2+rng.uniform(-.72,.76)))) for f in bm.faces]
    obj=mesh('Eroded strata',pts,faces,'Shale0',smooth=False)
    for i in range(1,5):obj.data.materials.append(bpy.data.materials['Shale'+str(i)])
    obj.data.polygons.foreach_set('material_index',colors)
    bm.free()

def lamp():
    material('Enamel',(.082,.115,.136),.58,.32)
    material('Lens',(.995,.73,.31),.23,.29)
    cyl('Foot',(0,0,.08),.183,.16,'Gunmetal')
    cyl('Post',(0,0,1.89),.083,3.72,'Enamel')
    for h in (.241,3.39,3.71):
        cyl('Collar',(0,0,h),.101,.09,'Silver')
    pipe('Arm',[(0,0,3.61),(.29,0,3.73),(.83,0,3.73)],.088,'Enamel')
    pipe('Brace',[(0,0,3.17),(.611,0,3.731)],.041,'Silver')
    for z,r,h,m in [(3.611,.296,.115,'Lens'),(3.731,.341,.139,'Enamel'),(3.808,.284,.027,'Gold'),(3.83,.238,.056,'Lens')]:
        cyl('Lantern',(.949,0,z),r,h,m,edge=.027)
    for i in range(8):
        a=tau*i/8
        cyl('Fastener',(.949+.304*cos(a),.304*sin(a),3.806),.021,.019,'Silver')

if __name__=='__main__':
    out=Path(sys.argv[sys.argv.index("--")+1]).resolve()
    out.mkdir(parents=True,exist_ok=True)
    for key,build in [('rock',rock),('lamp',lamp)]:
        reset()
        daylight()
        build()
        frame(out,key,(0,0,1),roll=3.14159265,size=320,save=True,margin=1.046)
        frame(out,key+'-model',(1,-1,.65),size=320)
