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


def strip(piece,name,path,depth,mat,width=None):
    """Joined, individually editable short mouldings along a body contour."""
    from mathutils import Vector
    for start,end in zip(path,path[1:]):
        a,b=Vector(start),Vector(end)
        piece(name,(a+b)*.5,(width or depth,depth,(b-a).length+.004),
              mat,depth*.27,(b-a).to_track_quat("Z","Y").to_euler())


def detailing(piece,spec,deck,top,glass,track,nose,sections):
    from math import cos,sin
    category,w,d,key,wb,paint,*_=spec
    van=key=="van"
    pickup=key=="pickup"
    sports=key=="midship"
    r=.37 if pickup or van else .328
    # Local finish edits only. The builder resets Blender before each recipe.
    for key_mat,color,metal,rough in [
        ("Glass",(.008,.014,.026),.26,.21),(paint,{"Cobalt":(.012,.034,.133),
        "Automotive":(.011,.083,.275),"Teal":(.075,.19,.18),"Ivory":(.81,.79,.73),
        "Enamel":(.49,.041,.016)}[paint],.49,.26)]:
        mat=bpy.data.materials[key_mat]
        mat.diffuse_color=(*color,1)
        inputs=mat.node_tree.nodes["Principled BSDF"].inputs
        inputs["Base Color"].default_value=(*color,1)
        inputs["Metallic"].default_value=metal
        inputs["Roughness"].default_value=rough
    def height(y):
        for (a,_,h),(b,_,hh) in zip(sections,sections[1:]):
            if a<=y<=b:
                return h+(hh-h)*(y-a)/(b-a)
        raise ValueError(y)

    base=glass[-1][0]
    for s in (-1,1):
        # Swept windshield pillars. Preserve the rake on each body type.
        strip(piece,"Glass surround",[(s*track*a*.93,y*d,h-.021) for y,a,h in glass],.044,paint,.066)
        strip(piece,"Beltline",[(s*track*.91,(glass[0][0]+.015)*d,deck+.026),
                                  (s*track*.89,(base-.019)*d,deck+.021)],.022,"Chrome")
        for i in range(1 if sports else 2):
            y=glass[3][0]-.037-i*.124
            if y>glass[1][0]:
                piece("Door pull",(s*.976*track,y*d,deck-.143),(.042,.145,.038),"Zinc",.016)
        # Hood press lines follow section heights on short and long noses.
        start=max(base+.021,.306)
        ys=[start,(start+.457)/2,.457]
        for mul,thick,mat in [(1,.031,paint),(.91,.013,"Carbon")]:
            strip(piece,"Bonnet crease",[(s*track*x*mul,y*d,height(y)+.009)
                  for x,y in zip((.575,.468,.344),ys)],thick,mat)
        strip(piece,"Scuttle",[(s*track*.78,base*d,deck+.027),(s*track*.49,(base+.009)*d,deck+.032),
                                (0,(base+.012)*d,deck+.031)],.036,"Rubber")
        lamp=[(s*track*x,y*d,height(y)+offset) for x,y,offset in
              ((.785,.414,.002),(.722,.448,.004),(.524,.466,.009),(.361,.471,.012))]
        strip(piece,"Light well",lamp,.065,"Carbon",.121)
        strip(piece,"Daylight arc",[(x,y,z+.044) for x,y,z in lamp],.023,"Light")
        for x,y,z in lamp[1:3]:
            piece("Projector",(x,y-.019,z+.044),(.078,.078,.036),"Chrome",.009,form="round")
        strip(piece,"Front grille",[(0,.49*d,nose-.113),(s*.22*w,.483*d,nose-.099),
                                     (s*.268*w,.472*d,nose-.078)],.047,"Tar")
        if not van:
            strip(piece,"Tail recess",[(s*x*track,y*d,height(y)+.007) for x,y in
                  [(.82,-.426),(.76,-.461),(.43,-.473)]],.074,"Carbon",.103)
            strip(piece,"Tail light",[(s*x*track,y*d,height(y)+.053) for x,y in
                  [(.82,-.426),(.76,-.461),(.43,-.473)]],.033,"Enamel",.052)
        for sign in (-1,1):
            # Rim follows the physical axle instead of a fraction of body length.
            y=sign*wb/2
            arch=[(s*track*.989,y+(r+.031)*cos(i*pi/12),r+(r+.031)*sin(i*pi/12)) for i in range(13)]
            strip(piece,"Arch lip",arch,.039,"Carbon" if pickup or van else paint)
        if pickup:
            piece("Wheel tub",(s*.676,-wb/2,deck+.139),(.211,.803,.174),"Polymer",.067)
            piece("Load cleat",(s*.692,-.418*d,deck+.105),(.084,.108,.049),"Zinc")
        if van:
            piece("Rear door",(s*.408,-.484*d,1.33),(.791,.062,1.75),"Ivory",.03)
            piece("Rear window",(s*.403,-.491*d,1.73),(.685,.037,.648),"Glass")
            piece("Vertical tail lamp",(s*.823,-.479*d,1.19),(.109,.128,.829),"Enamel",.04)
            piece("Handle",(s*.114,-.493*d,1.211),(.141,.051,.059),"Rubber")
    if sports or key=="hatch":
        for s in (-1,1):
            for i in range(3):
                y=.391+i*.012
                piece("Bonnet louver",(s*.23*w,y*d,height(y)+.014),(.166,.032,.018),"Carbon",.007,(0,0,-s*.31))
    if van:
        piece("High brake light",(0,-.466*d,top+.015),(.481,.072,.049),"Enamel")
    elif pickup:
        piece("Cab brake light",(0,-.108*d,top+.031),(.446,.053,.04),"Enamel")
    else:
        piece("Deck edge",(0,-.468*d,deck+.014),(w*.59,.065,.051),"Carbon")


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
    detailing(piece,spec,deck,top,glass,track,nose,sections)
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
            anchor("wheel_"+station,(side*(track-.107),y,r))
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
        piece("Seal",(0,-.04*d,top+.049),(1.09,.762,.045),"Rubber",.02)
        piece("Sunroof",(0,-.04*d,top+.072),(1.01,.679,.026),"Glass")
    else:
        piece("Hatch lip",(0,-.43*d,deck+.079),(1.395,.118,.08),paint)
        piece("Shark fin",(0,-.152*d,top+.071),(.071,.187,.124),"Polymer",.033)
    for k,v in mounts.items():
        if k.startswith("wheel_"):
            wheel=bpy.data.objects["Tire "+k[6:]]
            if any(abs(a-b)>.00001 for a,b in zip(wheel.location,v)):
                raise ValueError("Off-axis mount "+k)
    return mounts
