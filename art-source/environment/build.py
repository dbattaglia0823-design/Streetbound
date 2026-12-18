"""Streetbound modular exteriors. Run with Blender 4, -- OUTPUT GROUP (0..2)."""
import json
import math
from pathlib import Path
from random import Random
import sys

import bpy
from mathutils import Vector

OUT, GROUP, *ONLY = sys.argv[sys.argv.index("--")+1:]
OUT = Path(OUT).resolve()
OUT.mkdir(exist_ok=True, parents=True)
KIT = json.loads(Path(__file__).with_name("kit.json").read_text())
materials = {}
if GROUP in ("skyline","vehicles"):
    sys.path.insert(0,str(Path(__file__).resolve().parent))
    from skyline import Yard, SURFACES
    KIT=json.loads(Path(__file__).with_name(GROUP+".json").read_text())
    if set(ONLY)-KIT.keys():
        raise ValueError("Unregistered recipe")



def finish(name, rgb, metal=0, rough=.55, grain=0, glow=0):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*rgb, 1)
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    links = mat.node_tree.links
    shader = nodes.get("Principled BSDF")
    for key, value in {"Base Color": (*rgb, 1), "Metallic": metal, "Roughness": rough,
                       "Emission Color": (*rgb, 1), "Emission Strength": glow}.items():
        shader.inputs[key].default_value = value
    if grain:
        noise = nodes.new("ShaderNodeTexNoise")
        noise.inputs["Scale"].default_value = 42
        noise.inputs["Detail"].default_value = 4
        bump = nodes.new("ShaderNodeBump")
        bump.inputs["Strength"].default_value = grain
        bump.inputs["Distance"].default_value = .046
        links.new(noise.outputs["Fac"], bump.inputs["Height"])
        links.new(bump.outputs["Normal"], shader.inputs["Normal"])
    materials[name] = mat


def palette():
    materials.clear()
    finish("Zinc", (.26,.30,.33), .55,.42,.25)
    finish("Tar", (.052,.061,.07), grain=.41)
    finish("Slate", (.11,.145,.18), .3,.52,.32)
    finish("Stone", (.46,.42,.35), grain=.38)
    finish("Ivory", (.8,.76,.65), .18,.45,.14)
    finish("Teal", (.018,.31,.34), .38,.3)
    finish("Enamel", (.63,.065,.027), .3,.39,.1)
    finish("Tile", (.42,.117,.059), grain=.27)
    finish("Glass", (.058,.17,.25), .46,.18)
    finish("Sky", (.17,.36,.47), .34,.22)
    finish("Gold", (.92,.46,.055), .33,.32)
    finish("Amber", (1,.44,.08), glow=1.5)
    finish("Light", (.98,.92,.74), glow=1.1)
    finish("Timber", (.37,.155,.05), grain=.36)
    for i, color in enumerate([(.022,.085,.03),(.058,.152,.042),(.15,.265,.061),(.25,.34,.099)]):
        finish("Leaf"+str(i), color, grain=.7)


def piece(name, position, size, mat, bevel=.035, rotation=(0,0,0), form='box'):
    # Mesh creation avoids repeatedly evaluating the whole scene for primitive operators.
    import bmesh
    mesh = bpy.data.meshes.new(name)
    bm = bmesh.new()
    if form == 'box':
        bmesh.ops.create_cube(bm, size=1)
    elif form == 'leaf':
        bmesh.ops.create_icosphere(bm, subdivisions=2, radius=.5)
    else:
        bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=24,
                              radius1=.5, radius2=.5, depth=1)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts[:])
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.location, obj.rotation_euler = position, rotation
    obj.data.materials.append(materials[mat])
    if bevel and form != 'leaf':
        edge = obj.modifiers.new("Rolled edge", "BEVEL")
        edge.width = min(bevel, min(size)*.42)
        edge.segments = 2
    return obj


def rim(x,y,z,w,d,t,h,mat):
    for sign in (-1,1):
        piece("Fascia", (x,y+sign*(d-t)/2,z), (w,t,h), mat)
        piece("Coping", (x+sign*(w-t)/2,y,z), (t,d-2*t,h), mat)


def air_unit(x,y,z):
    piece("Isolation pad", (x,y,z+.10), (2.55,1.52,.20), "Tar")
    piece("Heat exchanger", (x,y,z+.54), (2.39,1.36,.82), "Ivory")
    for dx in (-.57,.57):
        piece("Axial vent", (x+dx,y,z+.96), (1.01,1.01,.09), "Tar",form="round")
        for i in range(6):
            angle=i*math.pi/3
            piece("Impeller", (x+dx+.21*math.cos(angle),y+.21*math.sin(angle),z+1.012),
                  (.4,.13,.035),"Zinc", rotation=(0,0,angle+.4))
        piece("Hub", (x+dx,y,z+1.035), (.2,.2,.09), "Slate",form="round")


def lantern(x,y,z,w,d,n):
    piece("Roof lantern", (x,y,z+.32), (w,d,.64), "Slate")
    for i in range(n):
        for sign in (-1,1):
            piece("Insulated pane", (x-w/2+(i+.5)*w/n,y+sign*d*.235,z+.72),
                  (w/n-.085,d*.455,.115),"Glass" if sign<0 else "Sky",rotation=(-sign*.085,0,0))
    rim(x,y,z+.7,w,d,.09,.22,"Zinc")


def building(w,d,key):
    height = {"casino":12,"market":5,"cinema":9,"office":14,"works":8,"deck":10,"home":4.5}.get(key,5.1)
    accent = {"casino":"Gold","market":"Teal","cinema":"Enamel","diner":"Enamel","dealer":"Teal","works":"Gold","garage":"Enamel",
              "office":"Teal","home":"Ivory","fuel":"Gold","deck":"Teal"}[key]
    z=height
    piece("Plinth",(0,0,.19),(w-.22,d-.22,.38),"Slate")
    piece("Envelope",(0,0,z/2),(w-.6,d-.6,z),"Stone" if key=="home" else "Slate")
    for side in (-1,1):
        for floor in range(max(1,int(z/3.3))):
            for i in range(int(w/2)):
                x=(i-(int(w/2)-1)*.5)*1.92
                piece("Curtain wall",(x,side*(d*.5-.24),1.95+floor*3.15),(1.79,.16,2.52),
                      "Glass" if i%3 else "Sky")
        for i in range(int(d/3)):
            piece("Facade fin",(side*(w/2-.2),(i-(int(d/3)-1)/2)*2.9,z/2),(.27,.26,z),"Ivory")
    piece("Deck",(0,0,z),(w,d,.27),"Stone" if key=="deck" else "Tar")
    if key=="home":
        pitch=.43
        span=w*.5/math.cos(pitch)
        for sign in (-1,1):
            for i in range(23):
                x=sign*(i+.5)*w/46
                roof_z=z+(w/2-abs(x))*math.tan(pitch)+.23
                piece("Interlocking tile",(x,0,roof_z),(span/23+.045,d,.18),
                      "Tile" if i%4 else "Enamel",rotation=(0,sign*pitch,0))
            for i in range(1,22):
                piece("Tile joint",(sign*w/4,i*d/22-d/2,z+w*.25*math.tan(pitch)+.32),
                      (span,.03,.034),"Timber",rotation=(0,sign*pitch,0))
        piece("Ridge",(0,0,z+w*.5*math.tan(pitch)+.28),(.34,d,.28),"Tile")
        piece("Chimney",(-2,3,z+1.25),(1,1,2.5),"Stone")
        rim(-2,3,z+2.6,1.18,1.18,.21,.2,"Ivory")
        for i in range(3):
            piece("Solar collector",(2.55,-3+i*1.88,z+1.96),(3.79,1.8,.14),"Glass",rotation=(0,pitch,0))
        return
    rim(0,0,z+.38,w,d,.32,.62,"Stone")
    rim(0,0,z+.71,w,d,.37,.10,"Ivory")
    if key=="deck":
        for sign in (-1,1):
            for i in range(12):
                piece("Stall stripe",(sign*10.6,-14.85+i*2.7,z+.15),(5.2,.115,.025),"Ivory")
            piece("Aisle",(sign*8,0,z+.15),(.12,29.9,.025),"Gold")
        piece("Lift shaft",(0,11,z+1.95),(7,7,3.8),"Slate")
        rim(0,11,z+4,7,7,.28,.38,"Teal")
        air_unit(0,11,z+3.87)
        piece("Ramp shadow",(0,-6,z+.15),(5,15,.02),"Tar")
        for i in range(14):
            piece("Ramp tread",(0,-12.6+i,z+.19),(4.8,.16,.04),"Zinc")
        for sign in (-1,1):
            piece("Ramp guard",(sign*2.66,-6,z+.7),(.32,15,1.2),"Stone")
        return
    if key in ("works","garage","fuel","diner"):
        piece("Standing seam metal",(0,0,z+.17),(w-.86,d-.86,.075),"Zinc" if key!="diner" else "Ivory")
        for i in range(1,int(w*1.8)):
            piece("Seam",((i/int(w*1.8)-.5)*(w-1),0,z+.24),(.062,d-.9,.085),"Slate" if key=="works" else "Zinc")
    else:
        for i in range(1,8):
            piece("Flashing",(0,(i/8-.5)*(d-1),z+.16),(w-.8,.075,.05),"Zinc")
    if key=="works":
        for y in (-9,0,9):
            lantern(-2,y,z+.25,17,3.7,10)
            air_unit(11,y,z+.24)
    elif key=="casino":
        for i in range(3):
            a=16-3*i
            piece("Terrace",(0,1,z+.6+i),(a,a,1),"Slate",.14)
            rim(0,1,z+1.14+i,a,a,.21,.16,"Gold")
        for i in range(3):
            r=9-i*.87
            piece("Oculus",(0,1,z+3.4+.35*i),(r,r,.47),("Gold","Light","Glass")[i],form="round")
        for j in range(24):
            a=j*math.tau/24
            piece("Sunburst",(3.3*math.cos(a),1+3.3*math.sin(a),z+4.38),
                  (1.5,.11,.08),"Amber",rotation=(0,0,a))
        for side in (-1,1):
            for i in range(6):
                piece("Lantern",(side*12,-7+3*i,z+.8),(1.7,1.7,1.4),"Light" if i%2 else "Teal",.16)
            air_unit(side*11,10,z+.21)
    elif key=="cinema":
        for i in range(3):
            y=7-i*7
            piece("Auditorium",(0,y,z+.94),(18,6.4,1.62),"Slate")
            rim(0,y,z+1.8,18,6.4,.14,.2,"Enamel")
            for j in range(12):
                piece("Roof batten",(-8.25+1.5*j,y,z+1.82),(.075,6,.085),"Zinc")
            air_unit(-7,y,z+1.84)
        for i in range(2):
            piece("Marquee lamps",(0,-11+i*.56,z+.48),(19-i*3,.16,.19),"Amber")
    elif key=="market":
        for i in range(3):
            lantern(0,4.6-i*3.3,z+.15,10,2.5,6)
        for side in (-1,1):
            air_unit(side*7,4,z+.25)
            air_unit(side*7,0,z+.25)
        for j in range(15):
            piece("Awning",(-7+j,-4,z+.55),(.98,1.27,.22),"Teal" if j%2 else "Ivory")
    elif key=="office":
        piece("Mechanical penthouse",(-3,3,z+1.51),(11,16,2.9),"Slate")
        rim(-3,3,z+3,11,16,.23,.4,"Zinc")
        lantern(-3,3,z+2.97,8,12,5)
        for i in range(4):
            air_unit(7.6,10-3*i,z+.14)
            piece("Conduit",(4.5,10-3*i,z+.33),(4,.21,.24),"Zinc")
        lantern(0,-8,z+.15,15,3,9)
    elif key=="fuel":
        rim(0,0,z+.82,w,d,.57,.3,"Enamel")
        rim(0,0,z+1,w,d,.19,.1,"Gold")
        lantern(0,0,z+.25,6,6,4)
        air_unit(-6,4,z+.25)
    else:
        for sign in (-1,1):
            air_unit(sign*w*.29,d*.29,z+.24)
        lantern(0,-.5,z+.27,w*.55,d*.29,int(w*.36))
        if key=="dealer":
            for i in range(3):
                lantern((i-1)*4.4,5,z+.14,3.8,4,3)
    cap_y=-d*.5+1.79
    piece("Marquee",(0,cap_y,z+.99),(w*.74,3.3,.45),accent,.14)
    rim(0,cap_y,z+1.25,w*.72,3.08,.095,.09,"Light")
    font=bpy.data.curves.new("Lettering","FONT")
    font.body={"casino":"MARINER   CASINO","market":"NORTHLINE","cinema":"PIER   NINE","dealer":"M E R I D I A N","works":"F O U N D R Y   04","office":"E X C H A N G E",
               "fuel":"B E A C O N","garage":"S E R V I C E","diner":"S I G N A L"}[key]
    font.align_x=font.align_y="CENTER"
    font.size=min(1.95,w*.083)
    font.extrude=.038
    sign=bpy.data.objects.new("Tenant sign",font)
    bpy.context.collection.objects.link(sign)
    sign.location=(0,cap_y,z+1.26)
    sign.data.materials.append(materials["Tar" if accent=="Gold" else "Light"])


def prop(w,d,key):
    if key in ("tree","bush"):
        rng=Random(955 if key=="tree" else 481)
        z=4 if key=="tree" else .52
        piece("Trunk",(0,0,z/2),(.23,.23,z),"Timber",form="round")
        for i in range(260):
            a=rng.uniform(0,math.tau)
            r=rng.random()**.5*.385
            diam=rng.uniform(.076,.202)*w
            h=z+(.44-r)*w*.83+rng.uniform(-.08,.08)*w
            piece("Foliage",(r*w*math.cos(a),r*w*math.sin(a),h),(diam,diam*.92,diam*.81),
                  "Leaf"+str(rng.choice([0,1,1,2,2,3])),0,(a,r,a),"leaf")
        return
    if key in ("cargo","reefer"):
        color="Enamel" if key=="cargo" else "Ivory"
        piece("Freight body",(0,0,1.47),(w,d,2.88),color)
        rim(0,0,2.97,w,d,.099,.16,"Zinc")
        for i in range(1,int(d*3)):
            y=(i/int(d*3)-.5)*(d-.35)
            piece("Pressed rib",(0,y,2.94),(w-.37,.098,.094),color)
        for side in (-1,1):
            for end in (-1,1):
                piece("Twist lock",(side*(w/2-.14),end*(d/2-.14),3.06),(.23,.23,.12),"Tar")
        if key=="reefer":
            piece("Cooling pack",(0,6.8,3.16),(2.26,1.87,.48),"Zinc")
            for i in range(7):
                piece("Vent",(0,6.25+i*.18,3.42),(1.86,.095,.046),"Tar")
    elif key in ("wall","rail","fence","bench"):
        for side in (-1,1):
            piece("Support",(side*w*.39,0,.43),(.21,d,.86),"Slate")
        if key=="bench":
            for side in (-1,0,1):
                piece("Seat slat",(0,side*.22,.91),(w,.19,.08),"Timber")
            piece("Back",(0,d*.44,1.11),(w,.083,.62),"Timber")
        else:
            piece("Footing",(0,0,.15),(w,d,.30),"Stone" if key=="wall" else "Slate")
            piece("Spine",(0,0,.79),(w,d*.58,1.22),"Stone" if key=="wall" else "Zinc")
            for i in range(12):
                piece("Section",(w*((i+.5)/12-.5),0,1.43),(w/12-.018,d*.65,.09),
                      ("Enamel" if i%2 else "Ivory") if key=="wall" else "Zinc")
    else:
        piece("Post",(0,0,2.5),(.28,.28,5),"Zinc",form="round")
        piece("Head",(0,0,5),(w,d,.26),"Slate",.105)
        if key=="lamp":
            piece("Diffuser",(0,0,5.15),(w*.79,d*.79,.23),"Light",form="round")
        else:
            for i,mat in enumerate(["Enamel","Gold","Teal"]):
                piece("Signal",((i-1)*.36,0,5.19),(.29,.29,.12),mat,form="round")


def check(scene,cam,w,d,key):
    bpy.context.view_layer.update()
    graph=bpy.context.evaluated_depsgraph_get()
    tris=0
    used=set()
    points=[]
    for obj in scene.objects:
        if obj.type not in {"MESH","FONT"}:
            continue
        if not obj.active_material or (obj.type=="MESH" and obj.data.validate()):
            raise ValueError("Invalid model part "+obj.name)
        used.add(obj.active_material.name)
        part=obj.evaluated_get(graph)
        mesh=part.to_mesh()
        tris+=len(mesh.loop_triangles)
        points.extend(part.matrix_world@v.co for v in mesh.vertices)
        part.to_mesh_clear()
    if not 0<tris<=150000 or len(used)>24 or cam.location.xy.length or cam.rotation_euler.z:
        raise ValueError("Model budget or registration")
    for axis,extent in enumerate((w,d)):
        lo,hi=min(v[axis] for v in points),max(v[axis] for v in points)
        if max(abs(lo),abs(hi))>extent*.51 or hi-lo<extent*.83:
            raise ValueError((key,axis,lo,hi,extent))
    scene["model_height"]=max(v.z for v in points)
    print("MODEL",key,tris,len(used),round(scene["model_height"],3),",".join(sorted(used)))


def render(name, spec):
    kind,w,d,key=spec[:4]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene=bpy.context.scene
    scene.unit_settings.system="METRIC"
    palette()
    if GROUP in ("skyline","vehicles"):
        for label,values in SURFACES.items():
            finish(label,*values)
        yard=Yard(piece,rim,air_unit,lantern,1703+sum(map(ord,key)))
        if GROUP=="vehicles":
            from motors import coachwork
            sockets=coachwork(piece,spec)
            (OUT/(key+".mounts.json")).write_text(json.dumps(dict(
                units="m",forward="+Y",up="+Z",pivot=[0,0,0],mounts=sockets),indent=2))
        elif kind in ("building","garage"):
            yard.block(key,w,d)
        else:
            yard.cargo(key,w,d)
    elif kind in ("warehouse","garage","building","gas_station","house"):
        building(w,d,key)
    else:
        prop(w,d,key)
    scene.render.engine="CYCLES"
    scene.cycles.samples=16
    scene.cycles.max_bounces=3
    scene.cycles.use_denoising=False
    scene.render.image_settings.file_format="PNG"
    scene.render.image_settings.color_mode="RGBA"
    scene.render.film_transparent=True
    scene.render.resolution_percentage=100
    scene.world=bpy.data.worlds.new("Daylight")
    scene.world.color=(.52,.60,.72)
    scene.view_settings.view_transform="AgX"
    bpy.ops.object.light_add(type="SUN", location=(-32,38,51))
    light=bpy.context.object
    light.rotation_euler=(-light.location).to_track_quat("-Z","Y").to_euler()
    light.data.energy=3.65
    light.data.angle=.17
    bpy.ops.object.camera_add(location=(0,0,70))
    cam=bpy.context.object
    cam.data.type="ORTHO"
    cam.data.ortho_scale=max(w,d)*1.014
    scene.camera=cam
    scale=max(24,min(170,576/max(w,d)))
    if GROUP in ("skyline","vehicles"):
        scale=min(265,768/max(w,d)) if w>5 else min(265,432/max(w,d))
        if GROUP=="vehicles":
            scale=512/max(w,d)
        cam.data.ortho_scale=max(w,d)*1.04
        check(scene,cam,w,d,key)
    scene.render.resolution_x=round(w*scale)
    scene.render.resolution_y=round(d*scale)
    scene.render.filepath="//"+name+".png"
    bpy.ops.wm.save_as_mainfile(filepath=str(OUT/(name+".blend")),compress=True)
    scene.render.filepath=str(OUT/(name+".png"))
    bpy.ops.render.render(write_still=True)
    if GROUP in ("skyline","vehicles"):
        if GROUP=="vehicles":
            for obj in scene.objects:
                obj.hide_render=False
        target=Vector((0,0,scene["model_height"]*.46))
        cam.location=target+Vector((34,-48,39))
        cam.rotation_euler=(target-cam.location).to_track_quat("-Z","Y").to_euler()
        cam.data.ortho_scale=1.16*math.sqrt(w*w+d*d+scene["model_height"]**2)
        scene.render.resolution_x=scene.render.resolution_y=360
        scene.render.filepath=str(OUT/(key+".review.png"))
        bpy.ops.render.render(write_still=True)


for i,(name,spec) in enumerate(KIT.items()):
    if GROUP in ("skyline","vehicles"):
        if not ONLY or name in ONLY:
            render(name,spec)
    elif (i>=18 if GROUP=="night" else i%3==int(GROUP)):
        render(name,spec)
