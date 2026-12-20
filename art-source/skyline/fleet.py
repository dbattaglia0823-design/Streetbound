"""Fitted bodies. Use metres, +Y forward, component sockets at the chassis datum."""
import bpy,sys,json
from pathlib import Path
from math import pi,cos,sin,tau
from mathutils import Vector
HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE))
from studio import reset,material,mesh,solid,cyl,ring,pipe,M,frame,X,Y
from coach import paint,wells,loft,running_gear,box_truck,fascia
from coast import daylight

def finishes():
    paint()
    for name,color,metal,rough,coat in [
        ('Clear',(.013,.024,.042),.26,.23,.34),('Ceramic',(.77,.763,.741),.32,.32,.39),
        ('Lens amber',(.92,.24,.016),.34,.18,.72),('Pearl blue',(.012,.115,.493),.59,.245,.68),
        ('Pearl navy',(.018,.042,.119),.56,.263,.49),('Matte trim',(.029,.026,.028),.03,.66,0),
        ('Rotor',(.25,.262,.264),.8,.43,0),('Caliper',(.65,.026,.011),.38,.29,.45),
        ('Brushed',(.432,.454,.465),.92,.37,.15),('Carbon',(.016,.02,.023),.28,.42,.38)]:
        material(name,color,metal,rough,coat)
    for name,scale,strength in [('Tread',66,.24),('Matte trim',92,.16),('Carbon',118,.24),('Rotor',49,.09)]:
        tree=M[name].node_tree
        n=tree.nodes.new('ShaderNodeTexChecker' if name=='Carbon' else 'ShaderNodeTexNoise')
        n.inputs['Scale'].default_value=scale
        bump=tree.nodes.new('ShaderNodeBump')
        bump.inputs['Strength'].default_value=strength
        bump.inputs['Distance'].default_value=.002
        tree.links.new(n.outputs['Fac'],bump.inputs['Height'])
        tree.links.new(bump.outputs[0],tree.nodes.get('Principled BSDF').inputs['Normal'])
    anisotropy=M["Brushed"].node_tree.nodes.get("Principled BSDF").inputs.get("Anisotropic IOR Level")
    if anisotropy is not None:anisotropy.default_value=.65

def socket(key,pos):
    obj=bpy.data.objects.new('Mount.'+key,None)
    obj.location=pos
    obj.empty_display_size=.065
    bpy.context.collection.objects.link(obj)

def brakes():
    for wheel in list(bpy.context.scene.objects):
        if not wheel.name.startswith('Mount.wheel_'):continue
        x,y,z=wheel.location
        s=1 if x>0 else -1
        x+=s*.125
        cyl('Vented disc',(x,y,z),z*.533,.016,'Rotor',Y)
        solid('Caliper',(x+s*.008,y-z*.447,z+.024),(.021,z*.147,z*.457),'Caliper',.009)
        for i in range(5):
            a=i*tau/5
            cyl('Lug nut',(x+s*.058,y+.044*cos(a),z+.044*sin(a)),.01,.023,'Chrome',Y,segments=6)
        for i in range(19):
            a=i*tau/19
            cyl('Cooling bore',(x+s*.009,y+z*.426*cos(a),z+z*.426*sin(a)),.006,.004,'Onyx',Y,edge=0,segments=8)

def van():
    # High-roof panel van with a short falling bonnet and split barn doors.
    shell=loft('Cargo monocoque',[(y,w,.301,b,h,q) for y,w,b,h,q in [
        (-2.78,.848,1.24,2.34,.89),(-2.753,.959,1.32,2.441,.91),(-2.57,.998,1.37,2.51,.918),
        (-1.83,1.005,1.37,2.535,.923),(.63,1.005,1.37,2.535,.923),(1.21,.994,1.365,2.501,.89),
        (1.33,.989,1.351,2.427,.889),(1.96,.972,1.313,1.513,.888),(2.064,.95,1.25,1.389,.811),
        (2.56,.898,1.122,1.245,.817),(2.741,.699,1.097,1.147,.85),(2.78,.525,.981,1.099,.8)]],'Ceramic')
    wells(shell,[-1.806,1.977],.415)
    running_gear(.962,[-1.806,1.977],.364,False)
    loft('Bonded windshield',[(y,w,1.299,1.402,h,.949) for y,w,h in [
        (1.211,.827,2.49),(1.345,.942,2.469),(1.714,.965,1.984),(2.031,.945,1.515),(2.107,.818,1.433)]],'Clear')
    for side in [-1,1]:
        pipe("Bonnet shut",[(side*.836,2.136,1.379),(side*.689,2.394,1.307),(side*.527,2.694,1.168)],.009,"Graphite")
        pipe("Long wiper",[(side*.844,1.991,1.661),(side*.521,1.961,1.697),(side*.051,1.969,1.706)],.014,"Onyx")
        solid("Wide lamp housing",(side*.739,2.536,1.151),(.303,.224,.149),"Graphite",.042,(0,0,-side*.582))
        solid("White lens",(side*.748,2.544,1.199),(.282,.172,.094),"Lens",.038,(0,0,-side*.582))
        solid("Corner marker",(side*.838,2.488,1.231),(.053,.069,.038),"Lens amber",.015)
        pipe("Roof edge",[(side*.794,-2.517,2.493),(side*.815,.91,2.491)],.016,"Graphite")
    for i in range(-3,4):
        x=i*.216
        level=2.528-.029*(abs(i)/3)**2
        solid('Roof shadow',(x,-.764,level+.023),(.078,3.591,.023),'Brushed',.01)
        solid('Pressed roof channel',(x,-.764,level+.049),(.061,3.584,.045),'Ceramic',.019)
    for s in [-1,1]:
        solid('Barn door',(s*.454,-2.783,1.474),(.888,.077,1.903),'Ceramic',.049)
        solid('Recessed latch',(s*.094,-2.831,1.19),(.132,.043,.063),'Onyx',.016)
        solid('Side moulding',(s*1.005,-.306,.687),(.049,2.429,.134),'Matte trim',.022)
        solid('Sliding rail',(s*.992,-1.348,1.416),(.029,2.36,.058),'Brushed',.012)
        solid('Cargo door gap',(s*.995,.31,1.304),(.015,.015,1.899),'Graphite')
        solid('B pillar',(s*.967,.779,1.781),(.073,.158,.99),'Matte trim',.024)
        solid('Side glass',(s*.972,1.131,1.818),(.033,.623,.811),'Clear',.015,(0,-s*.063,0))
        pipe('A pillar',[(s*.903,1.29,2.435),(s*.927,1.801,1.833),(s*.939,2.069,1.401)],.045,'Ceramic')
        solid('Mirror support',(s*1.085,1.652,1.537),(.251,.084,.059),'Matte trim')
        solid('Long mirror',(s*1.209,1.644,1.739),(.161,.193,.441),'Graphite',.061,(0,0,.128*s))
        solid('Mirror glass',(s*1.209,1.548,1.745),(.125,.026,.382),'Chrome',.009)
        solid('Hood crease',(s*.481,2.338,1.328),(.023,.513,.034),'Ceramic',.009,(-.29,0,0))
        solid('Wrap headlight',(s*.734,2.588,1.09),(.283,.193,.229),'Lens',.06,(0,0,-s*.584))
        solid('Turn signal',(s*.83,2.552,1.117),(.086,.115,.148),'Lens amber',.033)
        solid('Tall tail lens',(s*.932,-2.738,1.467),(.098,.162,1.253),'Scarlet',.039)
        solid('Reverse lens',(s*.938,-2.75,1.202),(.097,.164,.156),'Lens',.02)
        for i in range(3):solid('Hinge',(s*.851,-2.829,.653+i*.759),(.069,.043,.082),'Brushed')
        pipe('Gutter',[(s*.819,-2.65,2.46),(s*.849,-2.22,2.494),(s*.846,1.079,2.491)],.019,'Brushed')
    solid('Center brake lamp',(0,-2.676,2.47),(.421,.083,.064),'Scarlet',.016)
    for s in [-1,1]:solid('Bumper',(0,2.753*s,.473),(1.931,.173,.271),'Matte trim',.063)
    fascia(1.163,2.751,.944)
    solid('Radiator mouth',(0,2.843,.471),(.96,.062,.139),'Onyx',.016)
    cyl('Exhaust',(.682,-2.712,.299),.043,.352,'Brushed',X)
    socket('roof_rack',(0,-.76,2.573))

def freight():
    box_truck()
    # Raise the cab glass line and darken the cab/box break.
    for obj in bpy.context.scene.objects:
        if obj.name.startswith('Windshield'):
            obj.scale.y=1.106
            obj.location.y=-.144
        if obj.name.startswith('Headlamp'):
            obj.location.z+=.036
        if obj.name.startswith('Indicator'):
            obj.location.z+=.059
    solid('Roof flashing',(0,.955,3.138),(2.02,.041,.047),'Graphite',.012)
    solid('Cab visor',(0,1.7,2.248),(1.747,.082,.052),'Ceramic',.017)
    for x in [-.836,.836]:
        cyl('Beacon',(x,-2.88,3.149),.042,.029,'Lens amber')
    for i in range(-2,3):
        solid('Cab light surround',(i*.319,1.597,2.255),(.092,.134,.032),'Graphite',.012)
    for obj in bpy.context.scene.objects:
        if obj.name.startswith('Roof strip'):obj.data.materials[0]=M['Brushed']
        if obj.name.startswith('Dry box'):obj.data.materials[0]=M['Ceramic']
        if obj.name.startswith(('Mirror shell','Mirror.')) or obj.name=='Mirror':
            obj.location.x*=1.019
    for s in [-1,1]:
        solid('Door shut',(s*.959,1.164,1.203),(.015,.017,.944),'Graphite')
        solid('Lower mirror brace',(s*1.136,1.775,1.501),(.188,.04,.043),'Matte trim')
        solid('Corner cap',(s*.972,-2.927,3.155),(.139,.119,.05),'Brushed',.012)
        solid('Fender reflector',(s*.953,2.354,1.108),(.052,.171,.049),'Lens amber',.011)
        for j in range(9):
            solid('Box reflector',(s*.916,-2.836+.432*j,.803),(.114,.177,.051),'Red' if j%2 else 'White')
        pipe('Drip edge',[(s*.974,-2.897,3.15),(s*.981,.937,3.15)],.012,'Chrome')
        pipe('Wiper',[(s*.771,2.177,1.649),(s*.48,2.113,1.752),(s*.047,2.125,1.761)],.016,'Onyx')
    socket('box',(0,-.986,.793))

def masks(out,key,flip):
    # The editable scene has already been saved. Render semantic channels using
    # the exact same evaluated geometry and framing, including transparent edges.
    for name,mat in M.items():
        paint=name in ('Deep blue','Lagoon','Olive','Satin ice','Champagne','Candy red','Silver mist','Gunmetal','Interceptor','Ceramic','Pearl','Pearl navy','Pearl blue','Velocity red','Rally gold','Taxi chrome','Satin spoiler')
        glass=name in ('Window black','Smoke','Clear','Tint')
        light=name in ('Blue beacon','Lens','Lens amber','Scarlet','Red','Gold')
        tree=mat.node_tree
        flat=tree.nodes.new('ShaderNodeEmission')
        flat.inputs[0].default_value=(float(paint),float(glass),float(light),1)
        tree.links.new(flat.outputs[0],tree.nodes.get('Material Output').inputs['Surface'])
    bpy.context.scene.view_settings.view_transform='Raw'
    bpy.context.scene.view_settings.look='None'
    bpy.context.scene.cycles.samples=3
    frame(out,key+'-mask',(0,0,1),roll=flip,size=704,margin=1.062)

def build(out,key,fn):
    reset()
    finishes()
    fn()
    brakes()
    for obj in bpy.context.scene.objects:
        if obj.type not in ('CURVE','MESH'):continue
        group=obj.name.split('.')[0]
        obj['part']=group
        obj['model']=key
        if group.startswith('Radial'):obj['socket']='wheel_'+group.split()[-1]
    daylight()
    scene=bpy.context.scene
    if scene.get('strip_lights'):
        # Long softbox highlights describe compound curves even at traffic scale.
        scene.world.color=(.28,.31,.36)
        for light in scene.objects:
            if light.type=='LIGHT':
                light.data.size=1.31
                light.data.size_y=6.38
                light.data.energy*=1.19
        scene.view_settings.look='AgX - High Contrast'
    if scene.get('coachwork_lighting'):
        # Place long reflections down the outer edges. Leave the central
        # roof, rear glass and scoop free of a transverse softbox glare.
        for light in scene.objects:
            if light.type=='LIGHT':light.data.energy*=.41
        for side in (-1,1):
            bpy.ops.object.light_add(type='AREA',location=(side*4.2,.45,7.3))
            lamp=bpy.context.object
            lamp.name='Longitudinal reflector'
            lamp.rotation_euler=(Vector((0,0,1))-lamp.location).to_track_quat('-Z','X').to_euler()
            lamp.data.shape='RECTANGLE'
            lamp.data.size=.94
            lamp.data.size_y=6.08
            lamp.data.energy=604 if side==-1 else 465
            lamp.data.color=(1,.961,.912) if side==-1 else (.831,.904,1)
        scene.world.color=(.286,.291,.312)
    scene['catalog_id']=key
    scene['coordinate_frame']='metres +Y forward Z up'
    scene.cycles.samples=20
    mounts={o.name[6:]:list(o.location) for o in scene.objects if o.name.startswith("Mount.")}
    assert len([m for m in mounts if m.startswith('wheel_')])==4
    print("SOCKETS",key,json.dumps(mounts))
    for view,look in [('top',(0,0,1)),('front',(0,1,0)),('rear',(0,-1,0)),('side',(1,0,0)),
                      ('quarter',(1,1.55,.94)),('aft',(-1,-1.4,.87))]:
        top=view=='top'
        scene.cycles.samples=(64 if scene.get('strip_lights') else 32) if top else 14
        frame(out,key+'-'+view,look,roll=pi if top and (key.startswith('traffic-') or key=='police-crown-vic') else 0,
              size=704 if top else 352,save=top,margin=1.062 if top else 1.095)

    masks(out,key,pi if (key.startswith('traffic-') or key=='police-crown-vic') else 0)

if __name__=='__main__':
    params=sys.argv[sys.argv.index('--')+1:]
    out=Path(params[0]).resolve()
    out.mkdir(parents=True,exist_ok=True)
    from fleet_bodies import STATIONS,body
    batch={'traffic-06':van,'traffic-09':freight}
    batch.update({k:lambda k=k:body(k) for k in STATIONS})
    for key in params[1:] or list(batch):build(out,key,batch[key])
