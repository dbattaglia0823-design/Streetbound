"""Hand-authored plan and greenhouse stations from Streetbound artwork.
Station Y is measured from the chassis centre as a fraction of overall length.
Profile tuples are crown heights in metres, hood and roof are separate surfaces.
Civilian traffic has no specified wheelbases. Those sockets are art guides only.
"""
import json,sys,bpy
from math import pi,sin,cos
from pathlib import Path
from mathutils import Vector
from studio import pipe,solid,cyl,ring,mesh,material,M,X,Y
from coach import loft,running_gear,wells
from fleet import socket

# Plan curves ordered from the rear bumper to the nose. W/H are independently
# adjustable. The arches ride on the body, independent of the steering rig.
STATIONS={
 'traffic-00':[
 (-.5,.419,.817),(-.477,.821,.929),(-.423,.953,.991),(-.328,.997,1.038),(-.206,.958,1.001),(-.065,.935,.964),(.093,.938,.942),(.206,.941,.913),(.306,.979,.824),(.408,.912,.715),(.463,.746,.65),(.492,.429,.596),(.5,.186,.569)],
 'traffic-01':[
 (-.5,.632,.74),(-.488,.834,.873),(-.434,.935,.978),(-.358,.989,1.008),(-.203,.961,.945),(-.054,.933,.903),(.119,.941,.91),(.211,.948,.868),(.338,.998,.812),(.42,.937,.719),(.474,.813,.683),(.497,.522,.605),(.5,.223,.569)],
 'traffic-03':[
 (-.5,.642,.914),(-.483,.862,1.093),(-.427,.947,1.173),(-.345,.992,1.168),(-.174,.963,1.113),(.048,.943,1.078),(.184,.941,1.072),(.321,.989,1.017),(.409,.916,.949),(.466,.791,.871),(.495,.521,.796),(.5,.371,.757)],
 'traffic-04':[
 (-.5,.677,1.014),(-.489,.878,1.145),(-.463,.943,1.169),(-.345,.998,1.202),(-.211,.964,1.177),(-.113,.965,1.133),(.118,.949,1.085),(.222,.963,1.113),(.338,.99,1.072),(.404,.962,1.023),(.468,.833,.938),(.5,.478,.889)],
 'traffic-05':[
 (-.5,.695,1.041),(-.486,.892,1.101),(-.444,.969,1.172),(-.31,.987,1.153),(-.133,.962,1.124),(.127,.947,1.091),(.205,.956,1.06),(.298,.971,.993),(.359,.954,.886),(.443,.876,.772),(.482,.734,.724),(.5,.442,.651)],
 'subaru-wrx-sti-2013':[
 (-.5,.608,.827),(-.484,.773,.963),(-.439,.913,1.016),(-.343,.994,1.053),(-.284,.993,1.041),(-.228,.94,.986),(-.11,.915,.951),(.093,.932,.979),(.163,.969,.971),(.244,.999,.959),(.332,.996,.873),(.398,.943,.825),(.47,.852,.731),(.497,.574,.669),(.5,.33,.642)],
 'subaru-wrx-sti-2015':[
 (-.5,.657,.951),(-.473,.868,1.017),(-.404,.948,1.049),(-.299,.994,1.089),(-.176,.967,1.017),(-.023,.948,.985),(.153,.937,.987),(.218,.995,.952),(.348,.977,.886),(.428,.931,.839),(.463,.884,.796),(.493,.691,.735),(.5,.422,.681)],
 'acura-integra-type-r':[
 (-.5,.648,.791),(-.483,.821,.883),(-.411,.926,.947),(-.312,.973,.981),(-.15,.931,.911),(.018,.937,.894),(.151,.969,.907),(.32,.993,.823),(.408,.948,.746),(.481,.843,.631),(.499,.631,.596),(.5,.35,.591)],
 'acura-tlx':[
 (-.5,.41,.825),(-.479,.735,.921),(-.439,.898,1.004),(-.375,.956,1.033),(-.315,.991,1.062),(-.201,.932,.981),(.027,.919,.924),(.187,.964,.94),(.295,.992,.886),(.351,.965,.806),(.435,.914,.734),(.471,.749,.665),(.5,.332,.624)],
 'police-crown-vic':[
 (-.5,.623,.837),(-.486,.807,.955),(-.451,.879,1.011),(-.36,.928,1.039),(-.239,.951,1.041),(-.092,.938,.974),(.107,.947,.987),(.208,.951,.998),(.318,.952,.975),(.439,.895,.893),(.482,.773,.813),(.5,.426,.778)],
 'police-explorer':[
 (-.5,.717,1.149),(-.487,.882,1.214),(-.43,.965,1.249),(-.33,.988,1.247),(-.211,.966,1.201),(-.078,.961,1.161),(.129,.949,1.145),(.238,.974,1.172),(.328,1,1.147),(.421,.943,1.039),(.476,.815,.994),(.5,.449,.914)],
 'acura-integra':[
 (-.5,.48,.85),(-.487,.72,.91),(-.452,.854,.965),(-.38,.938,.99),(-.30,.969,1.025),(-.20,.956,.974),(-.05,.946,.931),(.065,.961,.947),(.19,.982,.951),(.302,.989,.874),(.406,.944,.791),(.454,.856,.754),(.482,.633,.712),(.5,.315,.641)],
 'chevrolet-corvette-c8':[
 (-.5,.83,.808),(-.488,.971,.825),(-.415,.994,.891),(-.32,1,.949),(-.247,.991,.912),(-.176,.963,.838),(-.083,.875,.706),(.043,.892,.738),(.16,.946,.789),(.284,.975,.827),(.36,.965,.761),(.444,.849,.634),(.487,.649,.529),(.5,.318,.503)],
 'traffic-02':[
 (-.5,.49,.911),(-.488,.749,1.026),(-.43,.905,1.049),(-.29,.981,1.054),(-.131,.957,.991),(.054,.958,.971),(.171,.965,.995),(.293,.981,.902),(.405,.91,.815),(.469,.802,.776),(.496,.59,.737),(.5,.406,.693)],
 'traffic-08':[
 (-.5,.861,1.27),(-.491,.955,1.273),(-.433,.973,1.288),(-.324,1,1.303),(-.194,.962,1.288),(-.125,.941,1.297),(.108,.943,1.301),(.231,.959,1.291),(.342,.993,1.278),(.424,.948,1.21),(.474,.806,1.162),(.499,.471,1.127)],
 'subaru-brz':[
 (-.5,.58,.809),(-.481,.807,.91),(-.436,.9,.938),(-.30,.982,.983),(-.22,.99,.914),(-.131,.932,.857),(.01,.906,.829),(.131,.945,.845),(.284,.993,.884),(.361,.973,.778),(.447,.85,.677),(.49,.729,.606),(.5,.421,.566)],
 'subaru-baja':[
 (-.5,.568,1.023),(-.487,.78,1.072),(-.449,.914,1.09),(-.398,.963,1.116),(-.309,.989,1.126),(-.239,.945,1.078),(-.115,.951,1.098),(.09,.962,1.059),(.205,.975,1.065),(.29,.993,1.05),(.389,.939,.949),(.435,.866,.904),(.472,.688,.855),(.49,.489,.833),(.5,.278,.801)],
 'audi-sport-quattro-s1':[
 (-.5,.797,.956),(-.481,.862,.97),(-.425,.89,.98),(-.392,1,.99),(-.179,1,1.007),(-.12,.894,.938),(.115,.892,.916),(.16,.999,.937),(.331,1,.913),(.398,.918,.851),(.476,.895,.81),(.497,.821,.768),(.5,.76,.701)],
 'traffic-07':[
 (-.5,.681,.968),(-.48,.847,1),(-.406,.954,1.041),(-.296,.996,1.054),(-.149,.964,1.037),(.086,.969,1.012),(.267,.99,.959),(.40,.959,.909),(.484,.818,.843),(.5,.548,.764)]
}
# Paint, wheel radius, front axle, rear glass foot, rear header, front header,
# front glass foot, highest point, roof half-width fraction, B pillar.
CABINS={
 'traffic-00':('Candy red',.341,.306,-.388,-.182,.054,.304,1.462,.641,-.027),
 'traffic-01':('Lagoon',.308,.297,-.406,-.245,.015,.311,1.441,.613,-.134),
 'traffic-03':('Satin ice',.387,.304,-.43,-.321,.075,.283,1.684,.692,-.111),
 'traffic-04':('Olive',.391,.311,-.462,-.354,.081,.271,1.786,.733,-.087),
 'traffic-05':('Champagne',.358,.326,-.458,-.362,.136,.335,1.819,.755,-.059),
 'subaru-wrx-sti-2013':('Gunmetal',.332,.294,-.403,-.279,-.071,.135,1.468,.596,-.167),
 'subaru-wrx-sti-2015':('Pearl',.337,.296,-.409,-.286,-.076,.134,1.475,.598,-.154),
 'acura-integra-type-r':('Ceramic',.309,.304,-.433,-.243,-.037,.179,1.328,.585,-.111),
 'acura-tlx':('Silver mist',.354,.304,-.416,-.322,-.088,.129,1.432,.682,-.213),
 'police-crown-vic':('Interceptor',.348,.292,-.318,-.191,.083,.216,1.486,.682,-.046),
 'police-explorer':('Interceptor',.394,.309,-.477,-.412,.004,.185,1.824,.801,-.12),
 'acura-integra':('Pearl',.335,.305,-.432,-.305,-.087,.139,1.431,.646,-.141),
 'chevrolet-corvette-c8':('Pearl blue',.333,.295,-.201,-.174,-.031,.179,1.219,.602,-.176),
 'traffic-02':('Pearl navy',.339,.306,-.371,-.195,.071,.267,1.466,.695,-.069),
 'traffic-08':('Pearl blue',.417,.316,-.145,-.118,.172,.304,1.925,.793,.009),
 'subaru-brz':('Velocity red',.319,.295,-.426,-.291,-.074,.118,1.277,.591,-.186),
 'subaru-baja':('Rally gold',.355,.292,-.303,-.219,-.014,.175,1.586,.661,-.116),
 'audi-sport-quattro-s1':('Ceramic',.332,.263,-.394,-.316,-.087,.089,1.344,.635,-.153),
 'traffic-07':('Taxi chrome',.35,.293,-.373,-.204,.106,.289,1.521,.722,-.087)
}
TRAFFIC={'traffic-00':(1.881,4.723,2.861),'traffic-01':(1.746,4.172,2.531),
         'traffic-03':(1.972,4.82,2.857),'traffic-04':(1.966,4.702,2.756),
         'traffic-05':(1.993,5.136,3.073),'traffic-02':(1.822,4.835,2.83),'traffic-08':(2.04,5.868,3.682),'traffic-07':(1.909,5.009,2.914)}

def dimensions(key):
    if key in TRAFFIC:return TRAFFIC[key]
    for file in ['player_vehicle_catalog','player_vehicle_additions','police_vehicle_catalog']:
        for car in json.loads((Path(__file__).resolve().parents[2]/'data'/(file+'.json')).read_text())['vehicles']:
            if car['id']==key:
                return tuple(car[k] for k in ['width_m','length_m','wheelbase_m'])
    raise KeyError(key)

def interp(rows,y):
    for (a,w,z),(b,q,h) in zip(rows,rows[1:]):
        if y<=b:
            f=max(0,(y-a)/(b-a))
            return w+(q-w)*f,z+(h-z)*f
    return rows[-1][1:]

def patch(name,point,mat,steps=14,rows=9):
    pts=[point(2*i/steps-1,j/rows) for j in range(rows+1) for i in range(steps+1)]
    indices=[(a,a+1,a+steps+2,a+steps+1) for j in range(rows) for a in range(j*(steps+1),j*(steps+1)+steps)]
    obj=mesh(name,pts,indices,mat)
    obj.modifiers.new('Panel return','SOLIDIFY').thickness=.009
    return obj

def trim(name,p,mat='Onyx',r=.012):
    pipe(name,[p(i/18) for i in range(19)],r,mat)

def body(key):
    material('Silver mist',(.286,.32,.388),.673,.265,.451)
    material('Interceptor',(.009,.011,.016),.45,.288,.271)
    material('Blue beacon',(.012,.082,.837),.37,.159,.639)
    material('Velocity red',(.522,.006,.014),.45,.238,.69)
    material('Rally gold',(.934,.444,.015),.45,.234,.56)
    material('Taxi chrome',(.91,.337,.0005),.496,.223,.39)
    material('Seat leather',(.031,.038,.046),.02,.57)
    material('Smoke',(.014,.027,.044),.04,.366,.057)
    shader=M['Smoke'].node_tree.nodes.get('Principled BSDF')
    # A thin tinted laminated pane. Leave the large moving highlights to MotorFinish.
    shader.inputs['Specular IOR Level'].default_value=.12
    glass=M['Smoke'].node_tree
    mix=glass.nodes.new('ShaderNodeMixShader')
    mix.inputs[0].default_value=.721
    pane=glass.nodes.new('ShaderNodeBsdfTransparent')
    pane.inputs[0].default_value=(.759,.842,.969,1)
    glass.links.new(shader.outputs[0],mix.inputs[1])
    glass.links.new(pane.outputs[0],mix.inputs[2])
    glass.links.new(mix.outputs[0],glass.nodes.get('Material Output').inputs['Surface'])
    material('Stitched',(.151,.17,.187),.08,.612)
    w,d,wb=dimensions(key)
    w/=2
    m,r,fa,back,rh,fh,front,high,q,pillar=CABINS[key]
    if key=='traffic-08':
        material('Deep blue',(.004,.047,.281),.612,.224,.432)
        material('Bed floor',(.055,.062,.073),.14,.618)
        material('Liner edge',(.012,.013,.016),.127,.547)
        m='Deep blue'
    pickup=key in ('traffic-08','subaru-baja')
    mid=key=='chevrolet-corvette-c8'
    rally=key=='audi-sport-quattro-s1'
    patrol=key.startswith('police-')
    sti=key.startswith('subaru-wrx-sti-')
    dc2=key=='acura-integra-type-r'
    tlx=key=='acura-tlx'
    commuter=key in ('traffic-00','traffic-01','traffic-03','traffic-04','traffic-05')
    electric=key=='traffic-00'
    if commuter:
        colors={'Candy red':(.546,.003,.014),'Lagoon':(.018,.237,.234),'Satin ice':(.485,.488,.543),
                'Olive':(.131,.143,.054),'Champagne':(.646,.447,.278)}
        material(m,colors[m],.518,.267,.468)
        material('Window black',(.006,.012,.019),.123,.314,.041)
    sedan=commuter or patrol or sti or tlx or key in ('traffic-02','traffic-07','acura-integra')
    brz=key=='subaru-brz'
    if key=='subaru-baja' or rally:
        material('Rally gold',(.967,.403,.004),.51,.224,.39)
    revised=brz or rally or sti or key in ('subaru-baja','traffic-07')
    if revised:
        # Use restrained cabin trim. Keep reflective trim below glazing.
        material('Stitched',(.058,.062,.069),.09,.516)
        material('Seat leather',(.063,.058,.054),.044,.547)
        material('Smoke trim',(.014,.018,.019),.011,.634)
        bpy.context.scene['strip_lights']=True
    sport=brz or sti or rally or key=='subaru-baja'
    if sport:
        # Tinted glass is partially reflective. Keep the wheel and seats visible
        # without painting an opaque strip across the cabin.
        mix.inputs[0].default_value=.634
        shader.inputs['Roughness'].default_value=.215
        shader.inputs['Specular IOR Level'].default_value=.48
        shader.inputs['Base Color'].default_value=(.029,.036,.048,1)
        clearcoat=M[m].node_tree.nodes.get('Principled BSDF').inputs
        clearcoat['Coat Roughness'].default_value=.151
        clearcoat['Coat Weight'].default_value=.62
        bpy.context.scene['coachwork_lighting']=True
    rows=STATIONS[key]
    front_axle=fa*d
    rear_axle=front_axle-wb
    ridge=.105 if mid else .147
    lower=.217 if pickup else .144
    base=loft('Lower tub '+key,[(y*d,x*w,lower,h-ridge,h,.842 if revised else .78) for y,x,h in rows],m,1 if rally else 2)
    wells(base,[rear_axle,front_axle],r+.051)
    if pickup:
        # Cut below the rail to recess the liner and leave a separate closed tailgate.
        rear=-.477*d
        bulkhead=(-.159 if key=='traffic-08' else -.283)*d
        depth=1.032 if key=='traffic-08' else .779
        tool=solid('Cargo cavity',(0,(rear+bulkhead)/2,depth+.36),(1.624*w,bulkhead-rear,.814),'Graphite',.044)
        tool.display_type='WIRE'
        tool.hide_render=True
        recess=base.modifiers.new('Cargo cavity','BOOLEAN')
        recess.operation='DIFFERENCE'
        recess.object=tool
        recess.solver='EXACT'
    running_gear(w*.928,[rear_axle,front_axle],r,False)
    for o in bpy.context.scene.objects:
        if o.name.startswith('Flared arch') and o.data.materials[0]==M['Pearl']:o.data.materials[0]=M[m]
    solid('Floor pan',(0,0,.231),(w*1.49,wb,.164),'Carbon',.04)
    # Continuous barrel crown, with a lower rear header on the fastbacks.
    drop=.094 if key in ('subaru-brz','acura-integra') else .037
    def roof(u,t):
        if sport:
            # Swept roof headers and rolled edges. Both glass surfaces use
            # these same coordinates so the seals sit on the actual join.
            taper=.063*(1-t)**2 if pickup else .024*(1-t)**2
            return (w*u*(q+.04*sin(t*pi)-taper),
                    (rh+(fh-rh)*t+.016*u*u*(1-2*t))*d,
                    high-.059*u**2-.037*u**6-drop*(1-t)**2-.029*t*t)
        return (w*u*(q+.027*sin(t*pi)),(rh+(fh-rh)*t)*d,high-.037*u**2-.028*u**6-drop*(1-t)**2-.025*t*t)
    patch('Removable targa' if mid else 'Crowned roof',roof,'Onyx' if tlx else 'Ceramic' if key=='police-crown-vic' else m)
    moon=tlx or key in ('acura-integra','traffic-02','subaru-baja')
    if moon:
        def sun(u,t):
            x,y,z=roof(u*.657,.52+t*.342)
            return x,y,z+.012
        patch('Moonroof',sun,'Clear')
        for s in [-1,1]:
            trim('Moonroof reveal',lambda t:sun(s,t))
            trim('Moonroof reveal',lambda t:sun(2*t-1,(s+1)/2))
    if pickup:
        for i in [-2,-1,1,2]:
            trim('Roof swage',lambda t:roof(i*.264,.071+t*.837),m,.016)
    def screen(u,t,f):
        roof_pt=Vector(roof(u,f))
        edge=front if f else back
        y=edge-(1 if f else -1)*(.029 if not pickup or f else .008)*u*u
        if sport:
            y+=(-1 if f else 1)*(.011 if f else .019)*u**4
        x,h=interp(rows,y)
        sill=Vector((w*x*.892*u,y*d,h+.015-.053*u*u))
        if sport:
            sill.x*=(.944 if f else .789 if pickup else .849 if brz or sti else .913)
        pt=sill.lerp(roof_pt,t)
        if sport:
            pt.x+=.023*u*sin(pi*t)
            pt.y+=(1 if f else -1)*.052*sin(pi*t)*(1-u*u)
        else:pt.y+=(1 if f else -1)*.056*t*(1-u*u)
        pt.z+=.057*sin(t*pi)*(1-.5*u*u)
        return pt
    for f in [0,1]:
        patch('Windshield' if f else 'Rear glass',lambda u,t:screen(u,t if f==0 else 1-t,f),'Smoke')
        for t in (0,1):trim('Screen seal',lambda u:screen(2*u-1,t,f),'Onyx',.016)
        for s in [-1,1]:
            trim('A pillar' if f else 'Sail',lambda t:screen(s,t,f),'Ceramic' if key=='police-crown-vic' else m,.035 if f else .051)
        for j in [-1,1]:
            if f:
                trim('Wiper',lambda t:screen(j*(.06+.768*t),.036+t*.045,1),'Matte trim',.009)
            elif not mid and not pickup:
                for t in [.17,.265,.36,.455,.55,.645,.74,.835]:
                    trim('Heater',lambda a:screen(a*1.782-.891,t,0),'Graphite',.0024)
        # Black parcel tray and dashboard keep body paint out of the cabin.
        def tray(u,t):
            pt=screen(u,t,f)
            pt.z-=.013+(.172 if f else .139)*t
            return pt
        patch('Instrument cowl' if f else 'Parcel tray',tray,'Onyx')
        for sign in [-1,1]:
            def seat(u,t):
                pos=tray(.427*sign+.229*u,.477+.467*t)
                pos.z+=.041+.037*sin(pi*t)+.016*u*u
                return pos
            patch('Bucket insert',seat,'Velocity red' if dc2 and f else 'Seat leather')
            for side in [-1,1]:
                trim('Seat piping',lambda t:seat(side*.931,t),'Stitched',.019)
            if not f and not revised:
                solid('Backrest pad',seat(0,.684),(.314,.136,.111),'Stitched',.049)
        if revised and not f:
            # Rear headrests sit behind a parcel shelf, not against the glass.
            for side in [-1,1]:
                solid('Rear restraint',tray(side*.435,.778),(.329,.154,.118),'Smoke trim',.056)
            if not pickup:
                trim('Brake repeater',lambda t:screen(.34*t-.17,.102,0),'Scarlet',.013)
        if f:
            trim('Defroster',lambda t:tray(1.586*t-.793,.208),'Graphite',.019)
            trim('Dash edging',lambda t:tray(1.541*t-.77,.39),'Stitched',.013)
            ring('Wheel leather',tray(-.414,.478),.145,.023,'Stitched',(.294,0,0))
            if revised:
                for spoke in [0,pi,1.5*pi]:
                    x,y,z=tray(-.414,.478)
                    pipe('Rim spoke',[(x,y,z),(x+.142*cos(spoke),y+.136*sin(spoke),z+.041*sin(spoke))],.023,'Graphite')
                solid('Wheel boss',tray(-.414,.478),(.127,.109,.069),'Smoke trim',.028)
            trim('Tunnel',lambda t:tray(0,.495+.458*t),'Graphite',.061)
            trim('Shifter',lambda t:tray(0,.674+.137*t),'Brushed',.019)
    # Separate side glazing follows both changing rakes, including the C8 flying buttress.
    for s in [-1,1]:
        def flank(u,t):
            a=(u+1)*.5
            p=screen(s,t,0).lerp(screen(s,t,1),a)
            p.x+=s*.044*sin(pi*a)*(1-t)
            p.z+=.019*sin(pi*a)
            if t>.85:p=p.lerp(Vector(roof(s,a)),(t-.85)/.15)
            return p
        patch('Quarter glass',flank,'Smoke')
        if brz or sti or key=='subaru-baja':
            # Close the C pillar with a painted sail from the glass to the shoulder.
            def sail(u,t):
                a=(u+1)/2
                p=screen(s,t,0)
                station=-.369 if pickup else -.426 if sti else -.421
                outer,z=interp(rows,station)
                out=Vector((s*w*outer*.915,d*station,z+.025))
                out=out.lerp(Vector(roof(s,.054)),t)
                return p.lerp(out,a)+Vector((s*.054,0,.036))*sin(pi*a)
            patch('Sail panel',sail,m)
            trim('Sail return',lambda t:sail(1,t),m,.015)
        trim('Window sill',lambda a:flank(a*2-1,0),'Onyx',.025)
        trim('Cantrail',lambda a:flank(a*2-1,1),m,.032)
        trim('Weatherstrip',lambda a:flank(a*2-1,.941),'Graphite',.015)
        pivot=(pillar-rh)/(fh-rh)
        trim('B pillar',lambda t:flank(pivot*2-1,t),'Onyx',.041)
        glass_pos=flank(.802,.184)
        y=glass_pos.y
        mirror=.986 if revised else 1.043
        pipe('Mirror arm',[glass_pos,(s*w*(mirror-.021),y-.04,glass_pos.z+.043)],.024,'Graphite')
        solid('Wing mirror',(s*w*mirror,y-.055,glass_pos.z+.054),(.185,.155,.113),'Carbon' if mid else m,.045,(0,0,s*.559))
        solid('Mirror lens',(s*w*(mirror+.007),y-.114,glass_pos.z+.06),(.149,.022,.078),'Chrome',.008,(0,0,s*.559))
        # Recessed interior visible through the laminated screens.
        seat_y=(fh-.064)*d
        solid('Bucket',(s*w*.449,seat_y,high-.34),(.437,.157,.482),'Seat leather',.065,(-.152,0,0))
        solid('Headrest',(s*w*.45,seat_y-.021,high-.207),(.236,.173,.172),'Onyx',.063)
        for j in [-1,1]:solid('Bolster',(s*w*.45+j*.184,seat_y+.061,high-.34),(.074,.162,.334),'Graphite',.03,(-.143,0,0))
        for y0 in ([back+.03,pillar,front-.04] if sedan or pickup else [pillar,front-.04]):
            pts=[]
            for j in range(9):
                y=y0-.021*sin(j*pi/8)
                x,z=interp(rows,y)
                pts.append((s*(x*w+.003),y*d,lower+.122+(z-lower-.235)*j/8))
            pipe('Door shut line',pts,.007,'Graphite')
        for y0 in ([pillar+.043,back+.094] if sedan or pickup else [pillar+.039]):
            x,z=interp(rows,y0)
            solid('Door handle',(s*x*w,y0*d,z-.137),(.037,.161,.039),'Chrome' if sedan else m,.014)
        solid('Side skirt',(s*w*.927,(front_axle+rear_axle)/2,lower+.041),(.094,wb-2*r-.08,.099),'Graphite' if pickup or mid else m,.029)
        socket('side_skirt_'+str(s),(s*w*.933,0,lower))
    ring('Steering rim',(-.367,(front-.059)*d,interp(rows,front)[1]+.126),.151,.018,'Graphite',(.571,0,0))
    solid('Dashboard',(0,(front-.043)*d,interp(rows,front)[1]+.048),(w*1.416,.231,.11),'Matte trim',.044)
    # Crown and power creases modelled separately from the fenders.
    def hood(u,t):
        y=front-.008+(.482-front)*t
        a,h=interp(rows,y)
        return (w*u*a*(.786-.179*t),d*(y-.022*u*u*(1-t)),h+.013+.025*sin(pi*t)-.014*u*u)
    patch('Frunk' if mid else 'Hood',hood,m)
    for s in [-1,1]:
        trim('Hood reveal',lambda t:hood(s,t),'Graphite',.007)
        trim('Fender ridge',lambda t:hood(s*(.785-.154*t),t),m,.012)
    trim('Hood leading edge',lambda t:hood(t*2-1,1),'Graphite',.007)
    if sport and not rally:
        for side in (-1,1):
            # Crown the arch above each axle and roll it into the shut line.
            # Use the existing width stations, keeping the sill envelope fixed.
            for axle,span in ((front_axle,.159),(rear_axle,.138)):
                def shoulder(u,t):
                    y=axle/d+span*(2*t-1)
                    a,h=interp(rows,y)
                    v=(u+1)*.5
                    width=.702+.261*v
                    z=h-.023-.094*v**3+(.047 if sti else .034)*sin(pi*t)*sin(pi*v)
                    return side*w*a*width,d*y,z
                patch('Pressed fender',shoulder,m,12,24)
            trim('Roof gutter',lambda t:roof(side*.96,.033+.934*t),'Graphite',.009)
    fascia_details(key,w,d,m,rally,mid,pickup,brz,sedan,hood)
    special(key,w,d,m,rally,mid,pickup,brz,hood,roof)
    if commuter:commuter_trim(key,w,d,m,roof,hood,rows,high)
    if key in ('subaru-baja','subaru-wrx-sti-2015'):
        for side in (-1,1):
            for axle in (front_axle,rear_axle):
                def bead(u,t):
                    a=pi*(.016+.968*t)
                    radius=r+.053+(u+1)*(.042 if pickup else .018)
                    y=axle+radius*cos(a)
                    x=interp(rows,y/d)[0]*w+.012
                    return side*(x+.017*(1-u*u)),y,r+radius*sin(a)
                patch('Arch cladding' if pickup else 'Arch return',bead,'Matte trim' if pickup else m,6,30)
            if pickup:
                solid('Rock guard',(side*w*.972,(front_axle+rear_axle)/2,.389),(.088,wb-2*r-.134,.287),'Matte trim',.036)
    if sti or tlx or dc2:performance_trim(key,w,d,m,roof,hood,rows)
    if patrol:interceptor(key,w,d,high,roof,rows)
    for name,y,z in [('front_bumper',.493,.39),('rear_bumper',-.493,.414),('hood',front,.937),('spoiler',-.464,rows[1][2]),('roof',(fh+rh)/2,high)]:
        socket(name,(0,d*y,z))
    bpy.context.scene['wheelbase_m']=wb
    bpy.context.scene['axles_from_catalog']=key not in TRAFFIC
    bpy.context.scene['body_width_m']=2*w
    bpy.context.scene['body_length_m']=d

def fascia_details(key,w,d,m,rally,mid,pickup,brz,sedan,hood):
    diff='Carbon' if mid or brz or rally else 'Graphite'
    z=interp(STATIONS[key],.462)[1]
    crest=interp(STATIONS[key],-.467)[1]
    mouth=.47 if mid else .83 if rally or pickup else .598 if brz else .531
    y=.494*d
    low=.565 if pickup else .348
    formed=brz or key.startswith('subaru-wrx-') or key in ('traffic-07','subaru-baja')
    grill=z-.258 if key=='subaru-baja' else low+.311 if pickup else z-.196 if sedan or rally else low
    # Individual convex end caps keep the bumper returns out of the wheel openings.
    for sign in (-1,1):
        line=[(x*w,d*sign*(.497-.049*abs(x)**3),low-.123) for x in [-.891,-.748,-.44,0,.44,.748,.891]]
        if formed:
            # Wrap the valance back into each corner of the shell.
            def apron(u,t):
                curve=.104 if key=='subaru-baja' else .076
                y0=.504-curve*abs(u)**(2.45 if key=='subaru-baja' else 4)-.011*t
                width,h=interp(STATIONS[key],sign*min(.5,y0))
                return .916*w*u,sign*d*y0,low-.086+(h-low+.054)*t
            patch('Bumper return',apron,m,30,8)
            line=[apron(j/18,0) for j in range(-18,19)]
        pipe('Lower splitter' if sign>0 else 'Rear valance',line,.054 if not pickup else .088,diff)
        if not formed:pipe('Bumper cover',[(x,j,h+.097) for x,j,h in line],.079,m)
        socket('bumper_'+str(sign),(0,d*sign*.493,low))
    if formed:
        mouth=.42 if pickup else .464 if brz else .386
        y=.502*d
    if key!='traffic-00':solid('Grille backing',(0,y,grill),(2*mouth*w,.116,.328 if pickup else .205),'Onyx',.039)
    for i in range(0 if key=='traffic-00' else 6):
        xy=(i-2.5)*(.047 if pickup else .028)
        solid('Grille louvre',(0,y+.059,grill+xy),(w*mouth*(1.83-.067*abs(i-2)),.023,.011),'Brushed' if pickup or rally else 'Graphite',.004)
    if (sedan and key!='traffic-00') or rally:
        pipe('Grille perimeter',[(-w*mouth,y+.039,grill+.085),(0,y+.082,grill+.039),(w*mouth,y+.039,grill+.085)],.022,'Chrome')
    for s in [-1,1]:
        if key in ('traffic-00','traffic-01','traffic-03','traffic-04','traffic-05'):
            # Individual lamp pockets hug the plan curve of each nose.
            foot,tip,inner,broad={
                'traffic-00':(.336,.467,.492,.187),'traffic-01':(.344,.472,.543,.214),
                'traffic-03':(.329,.454,.486,.177),'traffic-04':(.363,.462,.558,.178),
                'traffic-05':(.351,.475,.574,.147)}[key]
            def pocket(u,t):
                y0=foot+(tip-foot)*t
                a,h=interp(STATIONS[key],y0)
                x=.886+(.015 if key=='traffic-04' else .062)*sin(t*pi)-( .886-inner)*t*t
                return (s*w*(x+u*broad*.5*sin(pi*t)**.659),d*y0,h+.019-.025*u*u+.022*sin(pi*t))
            patch('Recessed bucket',pocket,'Carbon')
            for edge in [-1,1]:
                trim('Chrome eyelid',lambda t:pocket(edge*.978,t),'Chrome',.009)
            for n in range(3 if key=='traffic-03' else 2):
                x,y0,h0=pocket(-.114,.379+.165*n)
                cyl('Projector well',(x,y0,h0),.057,.019,'Chrome')
                cyl('Projector lens',(x,y0,h0+.011),.038,.026,'Lens')
            trim('Position blade',lambda t:pocket(-.723,.137+.723*t),'Lens',.014)
            solid('Headlight return',(s*w*.71,.463*d,z-.097),(.293,.135,.124),'Graphite',.049,(0,0,-s*.485))
            solid('Low beam',(s*w*.71,.475*d,z-.086),(.243,.051,.073),'Lens',.023,(0,0,-s*.485))
        elif brz or key.startswith('subaru-wrx-') or key in ('traffic-07','subaru-baja'):
            # The lamp bodies follow the bonnet slope. Each has a continuous
            # gasket and a shallow projector recess, without exposed lamp stalks.
            root,tip,inner,width,sweep={
                'subaru-brz':(.354,.462,.491,.199,.101),
                'subaru-wrx-sti-2013':(.352,.458,.509,.218,.054),
                'subaru-wrx-sti-2015':(.329,.442,.456,.183,.028),
                'traffic-07':(.362,.478,.457,.216,.095),
                'subaru-baja':(.383,.476,.482,.234,.066)}[key]
            def recess(u,t):
                y0=root+(tip-root)*t
                a,h=interp(STATIONS[key],y0)
                bow=.886+sweep*sin(pi*t)-( .886-inner)*t**(1.45 if key.endswith('2015') else 2)
                x=min(bow-.054,a-.129)+width*.45*u*(.15+.85*sin(pi*t)**.73)
                return s*w*x,d*y0,h+.049-.011*u*u-.015*t
            patch('Scalloped housing',recess,'Onyx',10,20)
            for edge in (-1,1):
                trim('Bezel',lambda t:recess(edge,t),'Graphite',.012)
            for a,radius in ((.412,.055),(.656,.043)):
                x,y0,h=recess(.08,a)
                cyl('Reflector',(x,y0,h+.005),radius,.018,'Chrome')
                cyl('Projector',(x,y0,h+.021),radius*.68,.017,'Clear')
                cyl('Beam',(x,y0,h+.033),radius*.39,.012,'Lens')
            trim('Daylight hook',lambda t:recess(-.72,.131+.804*t),'Lens',.011)
            trim('Marker',lambda t:recess(.49,.064+.17*t),'Lens amber',.012)
            trim('Fascia lens',lambda t:recess(.847,.235+.598*t),'Chrome',.009)
        elif key=='traffic-08':
            # Wide twin chambers with a C-channel daytime light bedded into the nose.
            x=s*w*.719
            y0=d*.466
            z0=z-.114
            solid('Lamp surround',(x,y0,z0),(.375,.217,.249),'Graphite',.048,(0,0,-s*.421))
            for j in [-1,1]:
                xc=x+j*.074
                yc=y0+.093-s*j*.031
                cyl('Truck beam',(xc,yc,z0),.061,.057,'Chrome',X)
                cyl('Truck lens',(xc,yc+.031,z0),.046,.021,'Lens',X)
            pipe('U lamp',[(x+s*u,y0+.108-u*.438,z0+h) for u,h in
                 [(-.168,.093),(.147,.093),(.167,.066),(.167,-.077),(.133,-.092),(-.166,-.092)]],.014,'Lens')
            solid('Corner amber',(x+s*.164,y0-.04,z0),(.044,.082,.133),'Lens amber',.011)
        elif rally:
            solid('Headlight box',(s*w*.704,.472*d,z-.097),(.318,.217,.196),'Onyx',.031)
            for j in [-1,1]:cyl('Halogen',(s*w*.704+.069*j,.499*d,z-.094),.063,.074,'Lens',X)
        else:
            # Distinct plan traces, including the swept C8 light and the Integra hooks.
            trace={
                'subaru-baja':[(.873,.354,.061),(.822,.393,.079),(.709,.425,.07),(.469,.449,.053)],
                'subaru-brz':[(.919,.331,.035),(.855,.398,.041),(.704,.436,.038),(.556,.458,.013)],
                'subaru-wrx-sti-2013':[(.898,.349,.046),(.815,.392,.038),(.66,.433,.049),(.423,.464,.012)],
                'subaru-wrx-sti-2015':[(.914,.371,.029),(.837,.409,.032),(.722,.44,.024),(.461,.461,.019)],
                'acura-tlx':[(.922,.302,.024),(.911,.349,.031),(.786,.385,.032),(.532,.421,.016)],
                'acura-integra-type-r':[(.748,.413,.02),(.681,.423,.032),(.568,.432,.034),(.492,.433,.026)],
                'police-crown-vic':[(.886,.423,.031),(.846,.451,.047),(.733,.472,.022),(.494,.484,-.013)],
                'police-explorer':[(.923,.382,.025),(.904,.411,.042),(.809,.441,.021),(.553,.476,-.008)],
                'chevrolet-corvette-c8':[(.872,.271,.014),(.856,.331,.022),(.797,.371,.014),(.494,.433,.03)],
                'acura-integra':[(.917,.369,.055),(.881,.399,.041),(.727,.436,.026),(.448,.469,-.003)],
                'traffic-08':[(.939,.414,.034),(.921,.446,.026),(.819,.469,.012),(.604,.488,-.011)],
            }.get(key,[(.912,.373,.027),(.846,.419,.021),(.714,.449,.015),(.499,.474,-.012)])
            lens=[(s*w*x,t*d,interp(STATIONS[key],t)[1]+a-(.073 if pickup else .039)) for x,t,a in trace]
            if key!='acura-integra-type-r':
                pipe('Headlamp gasket',lens,.064 if not pickup else .071,'Onyx')
            if mid or brz or sedan or pickup:
                # A tapered nacelle, with a separate bright leading arc and projector cells.
                def nacelle(u,t):
                    a=min(2,int(t*3))
                    pt=Vector(lens[a]).lerp(Vector(lens[a+1]),t*3-a)
                    pt.x-=s*(u+1)*(.142 if mid else .064)*(.211+.789*sin(t*pi))
                    pt.z+=.084+.016*(1-u*u)
                    return pt
                patch('Swept bezel',nacelle,'Carbon')
                trim('Light blade',lambda t:nacelle(.692,.069+.817*t),'Lens',.018)
                for frac in (.38,.545,.708):
                    p=nacelle(-.186,frac)
                    cyl('Quartz',p,.041,.023,'Chrome')
                    cyl('Diode',(p.x,p.y,p.z+.016),.024,.009,'Lens')
            pipe('LED signature',[(x,b+.027,h+.063) for x,b,h in lens],.021,'Lens')
            for i,(x,b,h) in enumerate(lens[1:]):
                cyl('Projector',(x,b+.041,h+.021),.047,.075,'Lens' if i else 'Chrome',X)
            if pickup:
                solid('Inset headlight',(s*w*.754,.468*d,z-.095),(.318,.176,.149),'Graphite',.035,(0,0,-s*.214))
                solid('Lamp bar',(s*w*.754,.481*d,z-.094),(.293,.031,.068),'Lens',.014,(0,0,-s*.214))
            if not mid:
                solid('Side indicator',lens[0],(.041,.111,.057),'Lens amber',.015)
        duct_y=.46*d
        solid('Corner duct',(s*w*.729,duct_y,low+.056),(.224,.165,.231),'Onyx',.026,(0,0,-s*.472))
        for j in [-1,0,1]:
            solid('Duct fin',(s*w*.722,duct_y+.089,low+.059+j*.049),(.181,.027,.011),'Graphite',.004,(0,0,-s*.472))
        rear=[(s*w*x,-d*f,crest+a) for x,f,a in
              ([(.927,.431,-.077),(.861,.484,-.091),(.297,.496,-.107)] if mid or rally else
               [(.903,.399,-.056),(.883,.438,-.052),(.714,.478,-.08),(.407,.487,-.084)])]
        if formed:
            rear=[(x*.939,y+.041,h+.034) for x,y,h in rear]
        pipe('Tail housing',rear,.077,'Graphite')
        pipe('Tail lens',[(x,y-.034,h+.048) for x,y,h in rear],.04,'Scarlet')
        pipe('Light guide',[(x,y-.067,h+.057) for x,y,h in rear],.014,'Red')
        if mid or brz:
            for j in [0,1]:
                cyl('Tail jewel',(s*w*(.512+.182*j),-.495*d,crest-.107),.072,.061,'Red',X)
        for j in range(2 if mid else 1):
            x=s*w*((.648+.147*j) if mid else .661)
            cyl('Tailpipe rolled lip',(x,-d*.481,low-.044),.066,.197,'Chrome',X)
            cyl('Tailpipe bore',(x,-d*.481-.104,low-.044),.052,.014,'Onyx',X)
            socket('exhaust_'+str(s)+'_'+str(j),(x,-d*.481-.105,low-.044))
    solid('Plate plinth',(0,-d*.491,crest-.289),(.467,.143,.169),'Matte trim',.026)
    solid('Plate',(0,-d*.491-.072,crest-.289),(.348,.011,.123),'Brushed')
    for i in range(-2,3):
        solid('Diffuser fence',(i*.144,-d*.459,low-.152),(.014,.368,.137),diff,.004,(-.164,0,0))

def special(key,w,d,m,rally,mid,pickup,brz,hood,roof):
    if mid:
        # Open flying buttresses, glass engine cover, valley intake and twin rally stripes.
        loft('Engine cover',[(a*d,b,.69,.785,h,.792) for a,b,h in
             [(-.46,.396,.869),(-.39,.492,.998),(-.26,.543,1.083),(-.191,.433,1.121)]],'Clear')
        for s in [-1,1]:
            for j in range(4):
                t=-.384+j*.029
                solid('Intake runner',(s*.174,t*d,1.126+(t+.334)*.603),(.183,.105,.039),'Scarlet',.016,(.148,0,s*.181))
                solid('Cam ribs',(s*.282,t*d,1.116+(t+.334)*.603),(.055,.093,.033),'Graphite',.01)
            pipe('Intake blade',[(s*w*.899,.071*d,.794),(s*w*.862,-.072*d,.831),
                                  (s*w*.803,-.167*d,.897),(s*w*.759,-.208*d,.938)],.046,'Carbon')
            pipe('Flying buttress',[(s*.566,-.161*d,1.148),(s*.621,-.259*d,1.084),(s*.694,-.388*d,.947),(s*.756,-.445*d,.871)],.086,m)
            pipe('Plenum',[(s*.137,-.384*d,1.021),(s*.127,-.299*d,1.086),(s*.093,-.248*d,1.11)],.051,'Scarlet')
            for j in range(5):
                y=-.417+j*.032
                solid('Heat extractor',(s*.486,d*y,1.03+(y+.375)*.659),(.162,.076,.032),'Carbon',.013,(.136,0,s*.314))
            pipe('Side intake',[(s*w*.925,-.223*d,.854),(s*w*.889,-.121*d,.613),(s*w*.854,.057*d,.34)],.088,'Carbon')
            for fn in [hood,roof]:
                def stripe(u,t):
                    x,y,z=fn(s*(.137+.091*u),t)
                    return x,y,z+.009
                patch('Stingray stripe',stripe,'Carbon',6,12)
        solid('Rear blade',(0,-.483*d,1.001),(w*1.884,.202,.067),'Carbon',.025,(-.115,0,0))
        for x in [-.625,.625]:solid('Blade support',(x,-.48*d,.899),(.092,.144,.201),'Carbon',.016)
    if key=='traffic-08':
        solid('Third brake light',(0,-.113*d,1.902),(.251,.068,.068),'Scarlet',.014)
        for side in [-1,1]:
            for x in [.679,.755]:
                trim('Bonnet line',lambda t:hood(side*x,.076+.866*t),m,.021)
            solid('Bed lock',(side*w*.844,-.458*d,1.353),(.048,.103,.019),'Onyx',.006)
        solid('Gate recess',(0,-.497*d,.868),(1.421,.057,.347),m,.027)
        solid('Release surround',(0,-.504*d,.997),(.439,.041,.122),'Graphite',.013)
        solid('Tailgate pull',(0,-.508*d,1.006),(.233,.039,.047),'Brushed',.013)
        solid('Towing step',(0,-.509*d,.462),(1.737,.179,.067),'Graphite',.023)
        for side in [-1,1]:
            solid('Running board',(side*.979,0,.231),(.139,2.213,.089),'Matte trim',.024)
            for t in [-.044,0,.044]:
                solid('Step groove',(side*.979+t,0,.276),(.015,2.152,.016),'Brushed',.004)
            solid('Tie hook',(side*.697,.495*d,.433),(.127,.124,.074),'Chrome',.019)
        trim('Front edge',lambda t:hood((t-.5)*1.979,.932),'Brushed',.012)
    if pickup:
        # A deep dark insert, perimeter caps and individual pressed floor ribs.
        end=-.145 if key=='traffic-08' else -.271
        height=1.032 if key=='traffic-08' else .779
        span=(end+.49)*d
        centre=-.49*d+.5*span
        solid('Bed liner',(0,centre,height),(1.607*w,span-.171,.071),'Bed floor' if key=='traffic-08' else 'Onyx',.031)
        for j in range(-8,9):
            solid('Bed rib',(w*j*.087,centre,height+.043),(.033,span-.18,.027),'Matte trim',.012)
        for s in [-1,1]:
            solid('Side cap',(s*.866*w,centre,height+(.269 if key=='traffic-08' else .350)),(.161,span,.101),m,.052)
            solid('Bed arch',(s*.708*w,centre,height+.109),(.273,span*.508,.196),'Matte trim',.083)
            solid('Wheel tub top',(s*.69*w,centre,height+.196),(.182,span*.397,.036),'Matte trim',.017)
            solid('Tie down rail',(s*.807*w,centre,height+(.32 if key=='traffic-08' else .396)),(.046,span*.962,.037),'Liner edge' if key=='traffic-08' else 'Brushed',.015)
            if key=='subaru-baja':
                pipe('Sport bar',[(s*w*.59,-.204*d,1.466),(s*w*.681,-.298*d,1.344),(s*w*.768,-.366*d,1.186)],.046,'Brushed')
                pipe('Rack rail',[(s*.555,-.19*d,1.467),(s*.589,-.15*d,1.666),(s*.601,-.035*d,1.666),(s*.567,-.03*d,1.472)],.033,'Graphite')
                if s==1:
                    for a in [-.142,-.036]:
                        solid('Cross rail',(0,d*a,1.684),(1.309,.049,.045),'Graphite',.012)
        solid('Tailgate cap',(0,-.487*d,height+(.244 if key=='traffic-08' else .340)),(1.711*w,.094,.121),m,.029)
        for side in [-1,1]:
            lamp_z=1.249 if key=='traffic-08' else 1.047
            solid('Wraparound stop lamp',(w*side*.863,-.473*d,lamp_z),(.153,.18,.257),'Scarlet',.045)
            solid('Reverse glass',(w*side*.866,-.473*d-.089,lamp_z-.041),(.133,.018,.041),'Lens',.008)
            solid('Inner bed return',(side*w*.782,centre,height+.125),(.057,span-.137,.236),'Onyx',.018)
        solid('Bed bulkhead',(0,d*end-.116,height+.134),(w*1.566,.083,.266),'Graphite',.022)
        solid('Gate latch',(0,-.495*d,height+.048),(.399,.076,.129),'Onyx',.019)
        socket('bed',(0,centre,height+.086))
    if rally:
        for s in [-1,1]:
            # Rolled returns wrap the original body instead of floating boxes.
            # A continuous sill links both arch extensions at the belt line.
            pipe('Group B sill',[(s*w*.981,d*y,.581) for y in (-.224,-.102,.061,.191)],.075,'Rally gold')
            for y0,y1 in ((-.436,-.105),(.088,.436)):
                def blister(u,t):
                    y=y0+(y1-y0)*t
                    x,h=interp(STATIONS[key],y)
                    a=(u+1)/2
                    lip=x-.254*(.35+.65*sin(pi*t)**.45)
                    return s*w*(lip+(x+.057-lip)*a),y*d,h+.035+.056*sin(pi*t)-.073*a**8
                patch('Box flare',blister,'Rally gold',12,24)
                trim('Folded seam',lambda t:blister(-1,t),'Rally gold',.014)
                def edge(u,t):
                    x,y,h=blister(1,t)
                    return x-s*.019*(1+u),y,h-.106*(1+u)
                patch('Arch skirt',edge,'Rally gold',4,24)
                for j in range(4):
                    trim('Flare vent',lambda a:blister(-.71+1.38*a,.332+.043*j),'Carbon',.014)
            for name,paint,offset,width in [('Chevron','Onyx',.0,.133),('Pinstripe','Scarlet',.157,.038)]:
                def stripe(u,t):
                    a=.186+.805*(u+1)/2
                    x,y,z=hood(s*a,.082+.21*a+offset+width*t)
                    return x,y,z+.014
                patch(name,stripe,paint,16,3)
            solid('Tail plane support',(s*.778,-.438*d,1.205),(.063,.202,.569),'Ceramic',.012,(-.209,0,0))
            solid('Intercooler vent',(s*.201,d*.382,.921),(.282,.133,.039),'Onyx',.012)
        for side in (-1,1):
            trim('Wing brace',lambda t:(side*.691,d*(-.463+.123*t),1.48-.45*t),'Brushed',.018)
            trim('Service hatch',lambda t:roof(.519*side,.202+.554*t),'Graphite',.006)
            trim('Service hatch',lambda t:roof(1.038*t-.519,.202 if side<0 else .756),'Graphite',.006)
        # Black cooling louvres separate the folded blade from the rear deck.
        solid('Cooling tray',(0,-.414*d,1.037),(1.5,.224,.067),'Carbon',.018)
        for j in range(4):
            solid('Rear extractor',(0,-.414*d+.047*(j-1.5),1.079),(1.439,.022,.034),'Graphite',.006,(.39,0,0))
        def wing(u,t):
            return (.938*u,d*(-.484+.054*t+.009*u*u),1.49-.061*t+.035*sin(pi*t)+.024*u*u)
        patch('Group B wing',wing,'Ceramic',32,10)
        for j in (0,1):
            trim('Wing edge',lambda t:wing(2*t-1,j),'Carbon',.016)
        for side in [-1,1]:
            solid('Wing fence',(side*.932,-.447*d,1.485),(.039,.341,.155),'Ceramic',.011,(-.137,0,0))
            trim('Wing spar',lambda t:wing(.821*side,t),'Brushed',.018)
        solid('Rally light shelf',(0,.447*d,.907),(1.507,.167,.108),'Graphite',.026)
        for s in [-1,1]:
            for j in range(2):
                cyl('Spot lamp',(s*(.558+j*.142),.468*d,.949),.071,.152,'Lens',X)
    if key=='acura-integra':
        for side in [-1,1]:
            pipe('Hatch frame',[(side*.581,-.306*d,1.277),(side*.701,-.381*d,1.123),(side*.753,-.421*d,1.016)],.047,m)
            for i in range(4):
                t=.469-.011*i
                solid('Jewel lamp',(side*(.416+.079*i),d*t,interp(STATIONS[key],t)[1]+.064),(.061,.044,.043),'Lens',.009)
        solid('Diamond mouth',(0,.482*d,.638),(.88,.194,.161),'Onyx',.061)
        for j in range(-6,7):
            solid('Mesh diamond',(j*.059,.504*d,.618),(.039,.017,.041),'Graphite',.003,(0,.72,0))
    if brz:
        def deck(u,t):
            y=-.474+.079*t+.043*u*u
            return w*u*(.766+.075*t),d*y,interp(STATIONS[key],y)[1]+.024+.042*(1-t)**3-.025*u*u
        patch('Ducktail',deck,m,24,10)
        trim('Deck break',lambda t:deck(t*2-1,0),'Graphite',.009)
        solid('Roof fin',roof(0,.05),(.05,.159,.112),m,.023,(-.35,0,0))
    if key=='acura-integra' or key=='traffic-02':
        h=.992 if not brz else .954
        pipe('Deck lip',[(x*w,-d*(.479-.041*abs(x)**3),h-.037*abs(x)) for x in [-.795,-.632,0,.632,.795]],.028,m)
        x,y,z=roof(0,.046)
        solid('Fin antenna',(0,y,z+.037),(.048,.156,.104),m,.018,(-.377,0,0))
    if key=='subaru-baja':
        induction(hood,m,.343,.108,.515,.087)
        for side in (-1,1):
            solid('Liner side wall',(side*w*.792,-.38*d,.956),(.054,.188*d,.336),'Matte trim',.015)
            solid('Rubber rail cap',(side*w*.895,-.38*d,1.183),(.123,.183*d,.048),'Matte trim',.019)
        solid('Tailgate inner skin',(0,-.474*d,.96),(1.57*w,.056,.337),'Matte trim',.015)
    if key=='traffic-07':
        solid('Metered roof light',(0,-.081*d,1.606),(.756,.299,.201),'Onyx',.046)
        for sign in [-1,1]:solid('Lamp glass',(0,-.081*d+sign*.118,1.606),(.542,.019,.159),'Lens')
        for pitch in [0,-pi/2]:
            lettering=bpy.data.curves.new('Taxi lettering','FONT')
            lettering.body='TAXI'
            lettering.align_x=lettering.align_y='CENTER'
            lettering.size=.194 if pitch else .254
            lettering.offset=.005
            lettering.extrude=.003
            lettering.materials.append(M['Onyx' if pitch else 'White'])
            board=bpy.data.objects.new('Dispatch roof sign',lettering)
            bpy.context.collection.objects.link(board)
            board.location=(0,-.081*d+(.129 if pitch else 0),1.607 if pitch else 1.707)
            board.rotation_euler=(-pitch,0,pi if pitch else 0)
        for i in range(8):
            for s in [-1,1]:solid('Check',(s*w*.973,-.971+i*.212,.844),(.024,.099,.102),'Onyx')


def interceptor(key,w,d,high,roof,rows):
    cruiser=key=='police-crown-vic'
    bar_y=-.002*d if cruiser else -.068*d
    solid('Extruded warning bar',(0,bar_y,high+.093),(1.242,.258,.103),'Graphite',.035)
    socket('signal_bridge',(0,bar_y,high+.093))
    for side in (-1,1):
        channel='Blue beacon' if side==(-1 if cruiser else 1) else 'Scarlet'
        for j in range(4):
            x=side*(.128+.131*j)
            solid('Optic',(x,bar_y,high+.125),(.125,.236,.111),channel,.019)
            for y in [-1,1]:
                solid('Emitter',(x,bar_y+y*.119,high+.128),(.079,.013,.045),'Lens',.004)
        solid('Warning bar foot',(side*.464,bar_y,high+.029),(.087,.128,.107),'Onyx',.018)
        center=.504*d
        pipe('Push hoop',[(side*.465,center,.222),(side*.465,center+.035,.783),
                           (side*.465,center,1.028),(side*.465,center-.133,.955)],.04,'Graphite')
        if cruiser:
            for a,b in [(-.201,-.054),(-.05,.115)]:
                def skin(u,t):
                    y=a+(b-a)*(u+1)*.5
                    x,z=interp(rows,y)
                    return (side*w*(x+.005-.019*(1-t)**4),d*y,.352+t*(z-.459))
                patch('Two tone door',skin,'Ceramic')
            cyl('A pillar spot',(side*.965,.164*d,1.103),.088,.116,'Brushed',X)
            cyl('Scene lens',(side*.965,.164*d+.058,1.103),.074,.015,'Lens',X)
        else:
            trim('Rail',lambda t:Vector(roof(.919*side,.099+.791*t))+Vector((0,0,.069)),'Graphite',.033)
            for t in [.102,.498,.884]:solid('Rail shoe',roof(.919*side,t),(.077,.177,.132),'Onyx',.015)
            for j in [.235,.515,.736]:
                trim('Pressed roof rib',lambda t:roof(j*side,.073+.698*t),'Interceptor',.014)
            solid('Rear pod',(side*.894,-.44*d,1.112),(.123,.248,.361),'Scarlet',.033)
            for y,z in [(.498*d,.965),(-.498*d,1.107)]:
                solid('Repeater',(side*.35,y,z),(.176,.064,.043),channel,.012)
    for z in [.418,.666]:solid('Nudge rail',(0,.504*d,z),(.956,.055,.072),'Matte trim',.018)
    if cruiser:
        solid('White bridge',(0,bar_y,high+.133),(.145,.243,.095),'Ceramic',.018)
        for y,z,scale,ink in [(-.109*d,high+.005,.264,'Interceptor'),(-.393*d,1.058,.142,'Ceramic')]:
            letters=bpy.data.curves.new('Patrol ID','FONT')
            letters.body='POLICE'
            letters.align_x=letters.align_y='CENTER'
            letters.size=scale
            letters.shear=.17
            letters.offset=.005
            letters.extrude=.002
            letters.materials.append(M[ink])
            sign=bpy.data.objects.new('Unit identifier',letters)
            bpy.context.collection.objects.link(sign)
            sign.location=(0,y,z)
    else:
        solid('Tail deflector',(0,-.466*d,high-.029),(1.618,.214,.068),'Interceptor',.024)


def induction(hood,m,half,base,lip,rise):
    # Sample the same bonnet patch for both ends of every cross-section.
    def scoop(u,t):
        f=base+(lip-base)*t
        a=half*(.86+.14*t)
        x,y,z=hood(u*a/hood(1,f)[0],f)
        crown=max(0,1-abs(u)**5)
        return x,y,z+.005+rise*crown*t**1.4
    patch('Pressed intake',scoop,m,30,15)
    def throat(u,t):
        x,y,z=scoop(.938*u,1)
        return x,y+.009+.102*t,z-rise*(1-abs(u*.938)**5)*t*.947
    patch('Intake throat',throat,'Onyx',24,5)
    for side in (-1,1):
        def cheek(u,t):
            x,y,z=scoop(side,t)
            return x+side*.034*(u+1),y,z-.009*(u+1)
        patch('Intake shoulder',cheek,m,4,10)
    trim('Intake lip',lambda t:scoop(2*t-1,1),m,.011)
    trim('Intake floor',lambda t:throat(2*t-1,1),'Graphite',.009)


def performance_trim(key,w,d,m,roof,hood,rows):
    wrx=key.startswith('subaru-wrx-sti-')
    early=key.endswith('2013')
    dc2=key=='acura-integra-type-r'
    if wrx:
        # The GR has circular projectors and a more upright scoop than the VA.
        induction(hood,m,.332 if early else .358,.148,.52 if early else .465,.089 if early else .073)
        for side in [-1,1]:
            solid('Driving lamp bezel',(side*w*.753,.463*d,.474),(.261,.181,.214),'Graphite',.031)
            cyl('Driving lamp',(side*w*.753,.483*d,.475),.067,.045,'Lens',(.5*pi,0,0))
            for j in range(3):
                solid('Extractor',(side*w*.967,.17*d,.766+j*.044),(.023,.138,.017),'Onyx',.006)
            for j in [0,1]:
                cyl('Quad exhaust sleeve',(side*(.527+.107*j),-.484*d,.271),.05,.166,'Chrome',X)
        solid('Central cooling duct',(0,.475*d,.692),(.796,.157,.151),'Onyx',.023)
        solid('Rally badge',(0,.494*d,.69),(.132,.023,.061),'Blue',.01)
    if wrx or dc2:
        h=1.157 if dc2 else 1.283 if early else 1.308
        for side in [-1,1]:
            a=.581 if wrx else .654
            pipe('Wing stay',[(side*a,-.417*d,interp(rows,-.417)[1]-.031),
                               (side*(a+.049),-.433*d,h-.062),(side*(a+.078),-.463*d,h)],.029 if wrx and not early else .043,m)
            solid('Wing tip',(side*w*.923,-.466*d,h),(.041,.331,.127),m,.017,(-.134,0,0))
            trim('C pillar return',lambda t:(side*w*(.711+.171*t),-d*(.269+.174*t),1.259-.254*t-.079*int(dc2)),m,.042)
        def plane(u,t):
            return w*u*.919,-d*(.489-.047*t-.019*u*u),h+.049*u*u+.017*sin(pi*t)
        if early:
            material('Satin spoiler',(.054,.059,.081),.496,.378,.172)
        patch('Bridge wing',plane,'Satin spoiler' if early else m,24,8)
        trim('Trailing lip',lambda t:plane(2*t-1,0),'Carbon' if wrx else m,.014 if wrx else .02)
        if wrx:
            trim('Airfoil leading edge',lambda t:plane(2*t-1,1),'Graphite',.014)
            for s in (-1,1):
                solid('Wing plinth',(s*.589,-.423*d,interp(rows,-.423)[1]+.029),(.128,.303,.081),'Carbon',.024)
            x,y,z=roof(0,.064)
            solid('Shark fin',(x,y,z+.033),(.051,.17,.098),m,.019,(-.29,0,0))
    if dc2:
        for s in [-1,1]:
            for j in range(2):
                x=s*(.432+j*.151)
                t=.424-j*.016
                h=interp(rows,t)[1]+.053
                for radius,offset,mat in [(.079,0,'Graphite'),(.064,.021,'Chrome'),(.051,.033,'Lens')]:
                    cyl('Round lamp',(x,t*d,h+offset),radius,.051,mat,(-.655,0,0))
        solid('Slim front grille',(0,.493*d,.549),(.893,.097,.081),'Onyx',.021)
    if key=='acura-tlx':
        for s in [-1,1]:
            for j in range(5):
                t=.415-.014*j
                cyl('Jewel',(s*(.514+j*.078),d*t,interp(rows,t)[1]+.071),.028,.018,'Lens')
            pipe('Pentagon grille rim',[(0,.504*d,.384),(s*.496,.48*d,.566),(s*.478,.458*d,.754),(0,.476*d,.791)],.022,'Brushed')
            trim('Bonnet flute',lambda t:hood(s*(.482+.431*t),t),'Silver mist',.025)
        solid('Fin antenna',(0,-.303*d,1.445),(.047,.176,.101),'Onyx',.018,(-.421,0,0))


def commuter_trim(key,w,d,m,roof,hood,rows,high):
    # The hatch uses a metal crown. The other four have distinct glass apertures.
    electric=key=='traffic-00'
    van=key=='traffic-05'
    hatch=key=='traffic-01'
    if not hatch:
        def panorama(u,t):
            width,a,b={'traffic-00':(.984,.011,.981),'traffic-03':(.701,.214,.867),
                       'traffic-04':(.633,.289,.841),'traffic-05':(.692,.162,.904)}[key]
            x,y,z=roof(width*u*(1-.068*(2*t-1)**6),a+(b-a)*t)
            return x,y,z+.011
        patch('Panorama',panorama,'Window black')
        for side in [-1,1]:
            trim('Roof gasket',lambda t:panorama(side,t),'Onyx',.014)
            trim('Roof gasket',lambda t:panorama(2*t-1,(side+1)/2),'Onyx',.014)
        if van or electric:
            for x in (-.48,.48):
                for j in range(2 if van else 1):
                    def pad(u,t):
                        pt=Vector(panorama(x+.298*u,.113+.443*j+.301*t))
                        pt.z+=.012+.024*sin(pi*t)*(1-u*u)
                        return pt
                    patch('Rear row under glass',pad,'Seat leather')
                    trim('Rear row piping',lambda t:pad(1.86*t-.93,.104),'Graphite',.015)
        trim('Glass crossbar',lambda u:panorama(u*2-1,.513),'Graphite',.023)
    if electric:
        solid('Dash display',(0,.237*d,1.091),(.394,.132,.213),'Onyx',.017,(.46,0,0))
        trim('Lower air slit',lambda t:((t-.5)*1.13,(.495-.034*(2*t-1)**2)*d,.344),'Onyx',.04)
        trim('Boot crease',lambda t:((t-.5)*1.435,(-.46+.047*(2*t-1)**2)*d,.967),'Candy red',.022)
        return
    if not hatch:
        for s in [-1,1]:
            def rail(t):
                pt=Vector(roof(s*.853,.069+.863*t))
                pt.z+=.078*sin(pi*t)**.369
                return pt
            trim('Roof runner',rail,'Graphite',.034)
            trim('Rail inlay',lambda t:rail(t)+Vector((0,0,.024)),'Brushed',.018)
            if van:
                solid('Slider track',(s*w*.979,-.206*d,1.016),(.038,1.775,.055),'Graphite',.011)
                solid('Slide handle',(s*w*.975,-.042*d,.894),(.036,.183,.038),'Brushed',.011)
            elif key=='traffic-04':
                solid('All terrain step',(s*w*.969,0,.218),(.156,1.972,.115),'Matte trim',.032)
            else:
                trim('Power dome',lambda t:hood(.721*s,t),m,.021)
    antenna=Vector(roof(0,.127))
    solid('Antenna',antenna+Vector((0,0,.042)),(.061,.161,.109),m,.023,(-.425,0,0))
    y=roof(0,0)[1]
    trim('Hatch spoiler',lambda t:((2*t-1)*w*.712,y-.035+.056*(2*t-1)**2,high-.064*(2*t-1)**2),m,.054)
    solid('High mount stop',(0,y-.094,high-.01),(.449,.032,.028),'Scarlet',.006)
    for s in [-1,1]:
        trim('Hatch light',lambda t:(s*w*(.538+.337*t),d*(-.476+.059*t*t),interp(rows,-.476+.059*t*t)[1]-.044),'Scarlet',.041)
