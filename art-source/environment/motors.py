"""Original loft bodies, in metres. Axis conventions match the rendered review frames."""
from math import pi
import bpy


def shell(name, stations, material, collection, radius):
    # Cross-sections are (longitudinal, half beam, lower edge, shoulder, crown).
    points=[]
    faces=[]
    for y,w,z,s,h in stations:
        cross=[(-.89*w,z),(-w,s),(-.91*w,h-.046),(-.63*w,h-.012),
               (0,h),(.63*w,h-.012),(.91*w,h-.046),(w,s),(.89*w,z)]
        points.extend((x,y,t) for x,t in cross)
    n=len(cross)
    faces.append(tuple(reversed(range(n))))
    for i in range(len(stations)-1):
        for j in range(n):
            a=i*n+j
            b=i*n+(j+1)%n
            faces.append((a,b,b+n,a+n))
    faces.append(tuple(range(len(points)-n,len(points))))
    mesh=bpy.data.meshes.new(name)
    mesh.from_pydata(points,[],faces)
    mesh.update()
    import bmesh
    bm=bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(bm,faces=bm.faces[:])
    bm.to_mesh(mesh)
    bm.free()
    obj=bpy.data.objects.new(name,mesh)
    collection.objects.link(obj)
    mesh.materials.append(bpy.data.materials[material])
    for face in mesh.polygons:
        face.use_smooth=True
    bevel=obj.modifiers.new("Panel radius","BEVEL")
    bevel.width=radius
    bevel.segments=3
    obj.modifiers.new("Panel normals","WEIGHTED_NORMAL")
    return obj


def coachwork(piece,spec):
    category,w,d,key,wb,paint,*_=spec
    cab_start,roof_start,roof_end,cab_end,deck,top={
        "sedan":(-.347,-.212,.087,.259,.94,1.46),
        "pickup":(-.126,-.095,.159,.275,1.13,1.89),
        "van":(-.477,-.45,.223,.346,1.09,2.33),
        "hatch":(-.41,-.209,.116,.258,.93,1.41),
        "midship":(-.191,-.114,.154,.355,.802,1.21)
    }[key]
    low=key=="midship"
    commercial=key in ("pickup","van")
    track=.452*w
    group=bpy.context.collection
    mounts={}
    def anchor(name,loc):
        mounts[name]=loc
        point=bpy.data.objects.new("Mount."+name,None)
        point.location=loc
        point.empty_display_size=.064
        group.objects.link(point)

    nose=.67 if low else .88 if not commercial else 1.03
    sections=[(-.495,.73,deck-.12),(-.474,.93,deck),(-.353,1,deck+.033),
              (-.21,.98,deck),(.07,.955,deck),(.29,.998,deck-.012),
              (.402,.96,nose),(.477,.82,nose-.088),(.496,.59,nose-.15)]
    shell("Body",[(y*d,a*track,.199,h-.164,h) for y,a,h in sections],paint,group,.056)
    glass=[(cab_start,.898,deck+.016),(roof_start,.792,top-.064),
           (roof_start+.04,.784,top),(roof_end,.768,top-.032),(cab_end,.889,deck-.013)]
    shell("Smoked glazing",[(y*d,a*track,deck-.177,deck-.081,h) for y,a,h in glass],"Glass",group,.044)
    roof=[(roof_start-.006,.755,top-.012),(roof_start+.055,.797,top+.041),
          (roof_end-.045,.78,top+.039),(roof_end+.015,.728,top-.008)]
    shell("Roof panel",[(y*d,a*track,h-.13,h-.092,h) for y,a,h in roof],paint,group,.033)
    anchor("roof",(0,(roof_start+roof_end)*.5*d,top+.05))
    anchor("hood",(0,.391*d,nose))
    anchor("spoiler",(0,-.45*d,deck))
    anchor("decal",(0,.398*d,nose+.01))
    for side in (-1,1):
        end="front" if side==1 else "rear"
        anchor(end+"_bumper",(0,side*.49*d,.37))
        piece(end+" valance",(0,side*.478*d,.293),(w*.76,.04*d,.244),"Carbon",.092)
        if side==1:
            piece("Intake",(0,.495*d,.42),(w*.55,.04,.135),"Rubber",.017)
        label="L" if side<0 else "R"
        anchor("skirt_"+label,(side*track,0,.26))
        anchor("widebody_"+label,(side*track,-wb/2,.74))
        anchor("exhaust_"+label,(side*w*.245,-d*.495,.26))
        piece("Exhaust",(side*w*.245,-d*.475,.266),(.104,.104,.21),"Chrome",.012,(pi/2,0,0),"round")
        piece("Sill",(side*.943*track,0,.248),(.116,wb-.61,.136),"Carbon")
        piece("Mirror",(side*w*.443,(cab_end-.043)*d,deck+.105),(.15,.24,.102),paint,.061,(0,0,-side*.26))
        piece("LED blade",(side*.31*w,.459*d,nose-.05),(.328,.108,.076),"Light",.034,(0,0,-side*.42))
        piece("Tail cluster",(side*.325*w,-.472*d,deck-.047),(.384,.087,.081),"Enamel",.027,(0,0,side*.18))
        piece("Signature",(side*.325*w,-.474*d,deck-.003),(.345,.043,.018),"Amber",.007,(0,0,side*.18))
        piece("Drip rail",(side*.72*track,(roof_start+roof_end)*d*.5,top-.016),
              (.039,(roof_end-roof_start)*d,.035),"Zinc")
        if not low:
            piece("B pillar",(side*.805*track,.002,deck+(top-deck)*.43),(.075,.119,(top-deck)*.86),
                  "Polymer",.015,(0,-side*.16,0))
        for sign in (-1,1):
            r=.37 if commercial else .328
            y=sign*wb/2
            station=("front_" if sign>0 else "rear_")+label
            anchor("wheel_"+station,(side*.892*track,y,r))
            for part,rad,thickness,offset,mat in [("Tire",r,.207,0,"Rubber"),("Rim",r*.715,.16,.031,"Zinc"),
                                                ("Brake rotor",r*.56,.154,.04,"Slate"),("Hub",.077,.161,.052,"Chrome")]:
                wheel=piece(part+" "+station,(side*(track-.107+offset),y,r),(2*rad,2*rad,thickness),
                            mat,.022,(0,pi/2,0),"round")
                wheel.hide_render=category=="playable"
    if key=="pickup":
        piece("Bed liner",(0,-.299*d,deck+.042),(1.53,.325*d,.059),"Rubber")
        for i in range(13):
            piece("Bed rib",((i-6)*.112,-.299*d,deck+.082),(.041,.305*d,.036),"Polymer")
        for side in (-1,1):
            piece("Bed rail",(side*.817,-.298*d,deck+.062),(.106,.352*d,.129),paint)
    elif key=="van":
        piece("Cargo compartment",(0,-.156*d,1.223),(1.793,.64*d,2.126),"Ivory",.139)
        for i in range(9):
            piece("Swage",((i-4)*.18,-.16*d,2.319),(.08,.548*d,.071),"Ivory")
        for y in (-1.89,.176):
            piece("Roof carrier",(0,y,2.409),(1.781,.103,.142),"Slate")
    elif low:
        for i in range(6):
            piece("Engine louver",(0,(-.24-i*.032)*d,deck+.065),(1.063-i*.05,.087,.059),"Carbon",rotation=(.22,0,0))
        for side in (-1,1):
            piece("Buttress",(side*.59,-.274*d,deck+.077),(.158,.244*d,.17),paint,.072,(-.162,0,side*.078))
            piece("Wing stand",(side*.477,-.458*d,deck+.087),(.052,.107,.229),"Carbon")
        piece("Wing",(0,-.458*d,deck+.213),(1.63,.136,.061),"Carbon",.024)
    elif key=="sedan":
        piece("Sunroof",(0,-.04*d,top+.052),(1.083,.678,.036),"Glass")
    else:
        piece("Hatch lip",(0,-.43*d,deck+.079),(1.395,.118,.08),paint)
        piece("Shark fin",(0,-.152*d,top+.071),(.071,.187,.124),"Polymer",.033)
    return mounts
