"""Original casino landmark: Blender 4.3+; dimensions in metres.
Run: blender -b --factory-startup -noaudio -t 8 --python art-source/casino/build_casino.py -- OUTPUT_DIR
Outputs editable .blend, orthographic overhead PNG and exterior review PNG.
"""
import bpy
import math
import sys
from pathlib import Path
from mathutils import Vector

out = Path(sys.argv[sys.argv.index("--") + 1]).resolve()
out.mkdir(parents=True, exist_ok=True)
bpy.ops.object.select_all(action="SELECT")
bpy.ops.object.delete(use_global=False)

def mat(name, rgb, metallic=0, roughness=.5, emission=0, noise=0):
    m = bpy.data.materials.new(name)
    m.diffuse_color = (*rgb, 1)
    m.use_nodes = True
    n = m.node_tree.nodes
    p = n.get("Principled BSDF")
    p.inputs["Base Color"].default_value = (*rgb, 1)
    p.inputs["Metallic"].default_value = metallic
    p.inputs["Roughness"].default_value = roughness
    p.inputs["Emission Color"].default_value = (*rgb, 1)
    p.inputs["Emission Strength"].default_value = emission
    if noise:
        tex = n.new("ShaderNodeTexNoise")
        tex.inputs["Scale"].default_value = 27
        tex.inputs["Detail"].default_value = 3
        bump = n.new("ShaderNodeBump")
        bump.inputs["Strength"].default_value = noise
        bump.inputs["Distance"].default_value = .045
        m.node_tree.links.new(tex.outputs["Fac"], bump.inputs["Height"])
        m.node_tree.links.new(bump.outputs["Normal"], p.inputs["Normal"])
    return m

stone = mat("Warm limestone", (.48,.39,.28), roughness=.68, noise=.24)
dark = mat("Charcoal granite", (.052,.063,.075), roughness=.56, noise=.28)
roof = mat("Weathered zinc roofing", (.15,.18,.20), metallic=.25, roughness=.68, noise=.45)
gold = mat("Brushed brass", (.68,.43,.16), metallic=.62, roughness=.29)
cream = mat("Ivory coping", (.66,.55,.40), roughness=.53, noise=.17)
black = mat("Black enamel", (.016,.021,.026), metallic=.23, roughness=.23)
glass = mat("Smoked teal architectural glass", (.055,.18,.22), metallic=.38, roughness=.21)
glass_light = mat("Warm illuminated glass", (.62,.30,.09), metallic=.12, roughness=.24, emission=.21)
neon = mat("Amber marquee tubes", (1,.48,.075), roughness=.29, emission=1.6)
ruby = mat("Deep ruby enamel", (.35,.018,.044), metallic=.3, roughness=.35)
redlight = mat("Ruby signage", (.82,.025,.08), emission=.6)
metal = mat("Galvanised mechanical equipment", (.29,.32,.34), metallic=.52, roughness=.62)
fan = mat("Vent grille graphite", (.035,.043,.048), metallic=.24)
walk = mat("Granite terrace tiles", (.31,.30,.28), roughness=.81, noise=.32)
sign = mat("Ivory lettering", (.96,.73,.37), metallic=.12, emission=.45)

def box(name, loc, dims, material, bevel=.035, angle=0):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc)
    ob = bpy.context.object
    ob.name = name
    ob.dimensions = dims
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    ob.rotation_euler.z=angle
    ob.data.materials.append(material)
    if bevel:
        mod=ob.modifiers.new("Rounded architectural edges","BEVEL")
        mod.width=bevel
        mod.segments=2
        ob.modifiers.new("Weighted normals","WEIGHTED_NORMAL")
    return ob

def disc(name, loc, radius, height, material, vertices=64, rotation=0):
    bpy.ops.mesh.primitive_cylinder_add(vertices=vertices, radius=radius, depth=height, location=loc)
    ob=bpy.context.object
    ob.name=name
    ob.rotation_euler.z=rotation
    ob.data.materials.append(material)
    bevel=ob.modifiers.new("Edge bevel","BEVEL");bevel.width=.045;bevel.segments=2
    ob.modifiers.new("Weighted normals","WEIGHTED_NORMAL")
    return ob

def ring(name, x, y, z, radius, thickness, material):
    bpy.ops.mesh.primitive_torus_add(location=(x,y,z),major_radius=radius,minor_radius=thickness,major_segments=96,minor_segments=8)
    ob=bpy.context.object;ob.name=name;ob.data.materials.append(material)
    return ob

def text_mesh(name, value, loc, size, material, rotation=(0,0,0), spacing=1.15):
    bpy.ops.object.text_add(location=loc,rotation=rotation)
    ob=bpy.context.object
    ob.name=name
    ob.data.body=value
    ob.data.align_x="CENTER"
    ob.data.align_y="CENTER"
    ob.data.size=size
    ob.data.space_character=spacing
    ob.data.extrude=.025
    ob.data.bevel_depth=.012
    # Use the built-in font; convert to mesh for a self-contained editable scene.
    ob.data.materials.append(material)
    bpy.ops.object.convert(target="MESH")
    return ob

def frame(name, x, y, z, w, d, thickness, material):
    for s in (-1,1):
        box(name,(x+s*(w-thickness)/2,y,z),(thickness,d,.14),material)
        box(name,(x,y+s*(d-thickness)/2,z),(w-.1,thickness,.14),material)

# Rectangular footprint includes the entrance podium. No exterior pavement or shadow.
box("Continuous 36 x 26 m podium",(0,0,.28),(36,26,.56),stone,.07)
box("Main casino hall",(0,1,3.6),(35.4,23.5,6.6),dark,.14)
box("Limestone base course",(0,1,1.2),(35.7,23.8,.5),stone)
box("Main cornice",(0,1,6.68),(36,24,.38),cream)
box("Lower flat roof",(0,1,6.96),(35.6,23.6,.20),roof)
frame("Lower brass perimeter",0,1,7.18,35.6,23.6,.35,gold)

# Continuous tall side walls with warm windows and art deco pilasters.
for s in (-1,1):
    for i in range(8):
        x=-15.4+i*4.4
        y=s*11.78+1
        for z in (2.45,4.55):
            box("Recessed window surround",(x,y,z),(2.85,.14,1.55),gold)
            box("Window",(x,y+s*.10,z),(2.55,.15,1.30),glass if (i+int(z))%3==0 else glass_light)
            box("Window mullion",(x,y+s*.19,z),(.09,.08,1.35),black)
        box("Art deco limestone pilaster",(x+1.95,y,3.65),(.49,.5,5.5),stone)
        box("Vertical copper fin",(x+1.95,y+s*.28,3.9),(.16,.19,4.9),gold)
    for i in range(6):
        y=-8.8+i*3.85
        x=s*17.72
        for z in (2.45,4.55):
            box("Side window surround",(x,y,z),(.15,2.5,1.55),gold)
            box("Side glazing",(x+s*.1,y,z),(.15,2.2,1.27),glass_light if i%3!=1 else glass)
            box("Side mullion",(x+s*.19,y,z),(.1,.08,1.3),black)
        box("Side pier",(x,y+1.65,3.7),(.42,.6,5.3),stone)
    # Corner towers and fan-shaped roof bands.
    x=s*13.45
    box("Side wing raised roof",(x,3.4,7.55),(7.9,15.5,1.0),stone,.12)
    box("Side wing cap",(x,3.4,8.14),(8.25,15.85,.23),dark)
    frame("Gold wing border",x,3.4,8.32,8.05,15.65,.26,gold)
    for j in range(5):
        box("Standing seam metal panel",(x-2.95+j*1.48,3.4,8.33),(.055,14.6,.07),metal,.012)
    # Mechanical enclosure: low-profile air con plus fan grilles.
    for y in (7.8,4.7):
        box("Air plant curb",(x,y,8.48),(4.4,2.6,.26),dark)
        box("HVAC housing",(x,y,8.91),(4.05,2.3,.70),metal,.08)
        for dx in (-1.02,1.02):
            disc("Fan recess",(x+dx,y,9.28),.85,.10,fan)
            ring("Vent edge",x+dx,y,9.36,.86,.05,metal)
            for n in range(7):
                a=n*math.tau/7
                box("Vent fin",(x+dx+.37*math.cos(a),y+.37*math.sin(a),9.37),(.7,.12,.065),metal,.012,a+.45)
            disc("Fan hub",(x+dx,y,9.39),.16,.1,metal,24)
    for y in (-2.1,-.2):
        box("Wing skylight curb",(x,y,8.50),(5.6,1.56,.22),gold)
        box("Blue skylight",(x,y,8.68),(5.25,1.28,.18),glass)
        for dx in (-1.74,0,1.74):box("Skylight ribs",(x+dx,y,8.82),(.08,1.3,.12),gold)
    box("Mechanical conduit",(x,6.2,8.5),(.21,7.4,.18),metal)
    box("Rooftop service hatch",(x,10.0,8.57),(2.0,1.1,.23),cream)

# Central stepped roof and rooftop marquee; bright recognizable overhead design.
box("Central stepped pavilion",(0,3.2,7.9),(18.0,17.2,1.7),dark,.14)
box("Central cornice",(0,3.2,8.85),(18.5,17.6,.32),gold,.08)
box("Central roof",(0,3.2,9.06),(17.9,17.05,.14),roof)
frame("Pavilion coping",0,3.2,9.24,17.95,17.1,.32,cream)
box("Roof marquee plinth",(0,-1.2,9.36),(15.6,5.8,.60),black,.13)
box("Ruby enamel face",(0,-1.2,9.70),(15.05,5.26,.13),ruby,.12)
frame("Marquee brass",0,-1.2,9.87,15.15,5.35,.16,gold)
text_mesh("CASINO roof sign","CASINO",(0,-.84,9.83),2.55,sign,spacing=1.16)
text_mesh("Casino brand","C R O W N   &   C H I P",(0,-2.82,9.83),.56,neon,spacing=1.1)
for x in (-6.72,6.72):
    disc("Chip endcap",(x,-.7,9.87),.59,.14,gold)
    disc("Ruby chip centre",(x,-.7,9.96),.38,.09,redlight)
# Circular skylight with radial brass bars and roulette-inspired enamel rim.
disc("Rotunda curb",(0,6.4,9.42),4.25,.55,stone)
disc("Rotunda bronze base",(0,6.4,9.74),4.03,.28,gold)
disc("Glazed oculus",(0,6.4,9.93),3.24,.20,glass)
for i in range(24):
    a=i*math.tau/24
    ob=box("Roulette-inspired tile",(3.61*math.cos(a),6.4+3.61*math.sin(a),9.94),(.64,.77,.13),ruby if i%2 else black,.035,a)
for i in range(8):
    a=i*math.tau/8
    box("Oculus glazing spoke",(1.58*math.cos(a),6.4+1.58*math.sin(a),10.07),(3.16,.09,.12),gold,.025,a)
for r in (1.18,3.25,3.99): ring("Oculus ring",0,6.4,10.08,r,.055,gold)
disc("Oculus centre medallion",(0,6.4,10.16),.88,.16,gold)
disc("Oculus centre inset",(0,6.4,10.26),.60,.10,ruby)
for x in (-6.5,6.5):
    for y in (4.7,7.8):
        box("Roof utility outlet",(x,y,9.34),(1.1,1.0,.3),metal)
        for i in range(5):box("Utility louvre",(x-.34+i*.17,y,9.52),(.055,.76,.07),fan,.012)

# Entrance canopy extends to the edge of the podium, not beyond its footprint.
box("Entry glass wall",(0,-10.86,2.2),(10.2,.24,3.3),glass,.045)
for x in (-4.5,-3,-1.5,0,1.5,3,4.5):
    box("Entrance mullion",(x,-11.02,2.18),(.11,.22,3.25),gold)
box("Entrance canopy slab",(0,-11.18,4.05),(13,3.45,.47),dark,.13)
box("Canopy coping",(0,-11.18,4.32),(13.2,3.58,.12),gold,.07)
box("Marquee canopy red inset",(0,-11.18,4.43),(11.85,2.76,.16),ruby,.1)
frame("Canopy light border",0,-11.18,4.56,12.55,3.08,.13,neon)
text_mesh("Entrance canopy lettering","CROWN & CHIP",(0,-11.19,4.54),1.15,sign,spacing=1.13)
for x in (-5.85,5.85):
    box("Canopy support",(x,-12.42,2.14),(.52,.52,3.78),stone,.05)
    box("Brass support band",(x,-12.42,3.55),(.63,.63,.35),gold)
for n in range(24):
    x=-6.05+n*.526
    disc("Canopy bulbs",(x,-12.67,4.48),.09,.09,neon,16)
# Front facade title faces the street; rooftop title survives overhead view.
text_mesh("Facade casino letters","CROWN & CHIP",(0,-10.96,5.40),.98,sign,(math.pi/2,0,0),1.15)
for x in (-15.2,-12.5,12.5,15.2):
    box("Front terrace tile",(x,-12.22,.61),(2.25,1.2,.09),walk,.03)
    box("Bronze entrance bollard",(x,-12.13,.95),(.18,.18,.75),gold)

# Cameras and fixed daylight rig.
scene=bpy.context.scene
scene.render.engine="CYCLES"
scene.cycles.samples=64
scene.cycles.use_denoising=False
scene.render.image_settings.file_format="PNG"
scene.render.image_settings.color_mode="RGBA"
scene.render.film_transparent=True
scene.render.resolution_percentage=100
scene.world.color=(.25,.25,.25)
scene.view_settings.view_transform="AgX"
def camera(name, pos, target, scale):
    bpy.ops.object.camera_add(location=pos)
    ob=bpy.context.object;ob.name=name
    ob.rotation_euler=(Vector(target)-ob.location).to_track_quat("-Z","Y").to_euler()
    ob.data.type="ORTHO";ob.data.ortho_scale=scale
    return ob
top=camera("Runtime overhead camera",(0,0,65),(0,0,0),36.4)
review=camera("Exterior review camera",(40,-62,48),(0,0,4.5),46)
def light(name, kind, pos, energy, target=(0,0,0), size=20):
    bpy.ops.object.light_add(type=kind,location=pos)
    ob=bpy.context.object;ob.name=name;ob.data.energy=energy
    ob.rotation_euler=(Vector(target)-ob.location).to_track_quat("-Z","Y").to_euler()
    if kind=="AREA":ob.data.shape="DISK";ob.data.size=size
    else:ob.data.angle=math.radians(12)
light("Sun key","SUN",(-25,-29,50),2.6)
light("Soft sky fill","AREA",(12,20,35),1900,size=22)
scene.camera=top
scene.render.resolution_x=1440
scene.render.resolution_y=1040
scene.render.filepath="//overhead.png"
# All objects in this source are original geometry and materials; no textures or fonts to relink.
bpy.ops.wm.save_as_mainfile(filepath=str(out/"Crown and Chip Casino.blend"),compress=True)
scene.render.filepath=str(out/"overhead.png")
bpy.ops.render.render(write_still=True)
scene.camera=review
scene.render.resolution_x=1000
scene.render.resolution_y=800
scene.render.filepath=str(out/"exterior.png")
bpy.ops.render.render(write_still=True)
