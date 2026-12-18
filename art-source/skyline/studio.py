"""Shared Blender 4 photo rig. Metres, +Z up. Only generated geometry enters the scene."""
from math import pi, tau, sin, cos
from pathlib import Path
import bpy
import bmesh
from mathutils import Vector, Euler

X=(pi/2,0,0)
Y=(0,pi/2,0)
M={}


def material(name,rgb,metal=.62,rough=.26,coat=0):
    mat=bpy.data.materials.new(name)
    mat.use_nodes=True
    mat.diffuse_color=(*rgb,1)
    p=mat.node_tree.nodes.get("Principled BSDF").inputs
    for attr,v in [('Base Color',(*rgb,1)),('Metallic',metal),('Roughness',rough),('Coat Weight',coat)]:
        p[attr].default_value=v
    M[name]=mat


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    M.clear()
    material("Cast",(.29,.33,.38),.81,.35)
    material("Silver",(.68,.73,.79),.91,.22)
    material("Gunmetal",(.074,.084,.108),.83,.29)
    material("Onyx",(.008,.011,.017),.31,.3)
    material("Tread",(.018,.019,.023),.04,.56)
    material("Red",(.71,.014,.013),.42,.21,.5)
    material("Gold",(1,.455,.013),.35,.27,.37)
    material("Blue",(.013,.085,.68),.51,.22,.5)
    material("Violet",(.38,.012,.59),.51,.24,.31)
    material("White",(.87,.89,.92),.21,.29)
    scene=bpy.context.scene
    scene.unit_settings.system="METRIC"
    scene.render.engine="CYCLES"
    scene.cycles.samples=24
    scene.cycles.max_bounces=4
    scene.cycles.use_denoising=False
    scene.render.film_transparent=True
    scene.render.image_settings.color_mode="RGBA"
    scene.render.image_settings.file_format="PNG"
    scene.render.resolution_percentage=100
    scene.world=bpy.data.worlds.new('Softbox')
    scene.world.color=(.29,.34,.42)
    scene.view_settings.view_transform='AgX'
    scene.view_settings.look='AgX - Medium High Contrast'
    for loc,power,w,h,color in [((-2,-2.4,3.8),410,2.8,1.1,(1,.89,.79)),
        ((2.3,.9,2.1),345,.52,3,(.65,.78,1)),((-.9,2.6,1.2),324,1.9,.34,(.77,.88,1)),
        ((1,-2,-.12),90,.42,2,(1,.94,.87))]:
        bpy.ops.object.light_add(type='AREA',location=loc)
        lamp=bpy.context.object
        lamp.rotation_euler=(-lamp.location).to_track_quat('-Z','Y').to_euler()
        lamp.data.energy=power
        lamp.data.shape='RECTANGLE'
        lamp.data.size=w
        lamp.data.size_y=h
        lamp.data.color=color
    bpy.ops.object.camera_add()
    scene.camera=bpy.context.object
    scene.camera.data.type="ORTHO"


def object_for(name,data,mat,loc=(0,0,0),rot=(0,0,0),edge=0):
    o=bpy.data.objects.new(name,data)
    bpy.context.collection.objects.link(o)
    o.location=loc
    o.rotation_euler=rot
    data.materials.append(M[mat])
    if edge:
        mod=o.modifiers.new('Machined edge','BEVEL')
        mod.width=edge
        mod.segments=3
        mod.harden_normals=True
        o.modifiers.new('Face normals','WEIGHTED_NORMAL')
    return o


def mesh(name,points,faces,mat,edge=0,smooth=True):
    data=bpy.data.meshes.new(name)
    data.from_pydata(points,[],faces)
    data.update()
    if data.validate():
        raise ValueError(name)
    for f in data.polygons:
        f.use_smooth=smooth
    return object_for(name,data,mat,edge=edge)


def solid(name,xyz,dims,mat,edge=.003,rot=(0,0,0),segments=0):
    bm=bmesh.new()
    if segments:
        bmesh.ops.create_cone(bm,cap_ends=True,cap_tris=False,segments=segments,radius1=.5,radius2=.5,depth=1)
        for f in bm.faces:
            f.smooth=len(f.verts)==4 and segments>=24
    else:
        bmesh.ops.create_cube(bm,size=1)
    bmesh.ops.scale(bm,vec=Vector(dims),verts=bm.verts[:])
    data=bpy.data.meshes.new(name)
    bm.to_mesh(data)
    bm.free()
    return object_for(name,data,mat,xyz,rot,min(edge,min(dims)*.43))


def cyl(name,xyz,r,h,mat,rot=(0,0,0),edge=.002,segments=48):
    return solid(name,xyz,(2*r,2*r,h),mat,edge,rot,segments)


def pipe(name,points,r,mat,loop=False):
    cv=bpy.data.curves.new(name,"CURVE")
    cv.dimensions="3D"
    cv.bevel_depth=r
    cv.bevel_resolution=3
    cv.use_fill_caps=True
    line=cv.splines.new("POLY")
    line.points.add(len(points)-1)
    for p,q in zip(line.points,points):
        p.co=(*q[:3],1)
        if len(q)==4:
            p.radius=q[3]
    line.use_cyclic_u=loop
    return object_for(name,cv,mat)


def ring(name,xyz,r,t,mat,rot=(0,0,0)):
    rot=Euler(rot).to_matrix()
    return pipe(name,[Vector(xyz)+rot@Vector((r*cos(i*tau/80),r*sin(i*tau/80),0)) for i in range(80)],t,mat,True)


def frame(out,key,direction,roll=0,size=384,save=False,margin=1.095):
    scene=bpy.context.scene
    cam=scene.camera
    rot=Vector(direction).to_track_quat('Z','Y').to_matrix()@Euler((0,0,roll)).to_matrix()
    cam.rotation_euler=rot.to_euler()
    bpy.context.view_layer.update()
    graph=bpy.context.evaluated_depsgraph_get()
    pts=[]
    tris=0
    for obj in scene.objects:
        if obj.type not in ('MESH','FONT','CURVE') or obj.hide_render:
            continue
        evaluated=obj.evaluated_get(graph)
        geo=evaluated.to_mesh()
        tris+=len(geo.loop_triangles)
        transform=rot.transposed()@evaluated.matrix_world.to_3x3()
        origin=rot.transposed()@evaluated.matrix_world.translation
        pts.extend(transform@v.co+origin for v in geo.vertices)
        evaluated.to_mesh_clear()
    if not 0<tris<450000:
        raise ValueError((key,tris))
    bounds=[(min(row[i] for row in pts),max(row[i] for row in pts)) for i in range(3)]
    center=Vector([(a+b)/2 for a,b in bounds])
    cam.location=rot@(center+Vector((0,0,15)))
    cam.data.ortho_scale=margin*max(b-a for a,b in bounds[:2])
    scene.render.resolution_x=scene.render.resolution_y=size
    scene.render.filepath="//"+key+".png"
    if save:
        bpy.ops.wm.save_as_mainfile(filepath=str(out/(key+".blend")),compress=True)
    scene.render.filepath=str(out/(key+".png"))
    bpy.ops.render.render(write_still=True)
    print('STUDIO',key,tris,len(pts))
