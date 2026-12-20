"""Active-world industrial props, with the original selection texture retained."""
from pathlib import Path
import sys,random,bpy
from math import pi,sin,cos,tau
from mathutils import Vector,Euler
sys.path.insert(0,str(Path(__file__).resolve().parent))
from studio import reset,material,solid,frame,cyl,M,pipe
from coast import daylight
from yard import Yard,freight


def grain(key,light,dark,dims,depth):
    material(key,light,.035,.689)
    tree=M[key].node_tree
    def link(a,out,b,i):tree.links.new(a.outputs[out],b.inputs[i])
    shader=tree.nodes.get('Principled BSDF')
    xyz=tree.nodes.new('ShaderNodeTexCoord')
    scale=tree.nodes.new('ShaderNodeVectorMath')
    scale.operation='MULTIPLY'
    scale.inputs[1].default_value=dims
    link(xyz,'Generated',scale,0)
    grain=tree.nodes.new('ShaderNodeTexNoise')
    for n,v in [('Scale',3.45),('Detail',5.6),('Roughness',.653),('Distortion',.446)]:
        grain.inputs[n].default_value=v
    link(scale,0,grain,0)
    ramp=tree.nodes.new('ShaderNodeValToRGB')
    for stop,loc,value in zip(ramp.color_ramp.elements,[.336,.664],[dark,light]):
        stop.position=loc
        stop.color=(*value,1)
    link(grain,0,ramp,0)
    occlusion=tree.nodes.new('ShaderNodeAmbientOcclusion')
    occlusion.inputs['Distance'].default_value=.169
    occlusion.samples=6
    mix=tree.nodes.new('ShaderNodeMixRGB')
    mix.blend_type='MULTIPLY'
    mix.inputs[0].default_value=.869
    link(ramp,0,mix,1)
    link(occlusion,'AO',mix,2)
    link(mix,0,shader,'Base Color')
    bump=tree.nodes.new('ShaderNodeBump')
    bump.inputs['Strength'].default_value=.346
    bump.inputs['Distance'].default_value=depth
    link(grain,0,bump,'Height')
    link(bump,0,shader,'Normal')


def pallet_stack():
    rng=random.Random(8721)
    material('Nail',(.066,.051,.034),.72,.471)
    material('Split',(.051,.016,.003),0,.767)
    for j in range(5):
        t=j/4
        grain('Pine '+str(j),(.574+.171*t,.222+.12*t,.072+.032*t),
              (.027+.062*t,.011+.022*t,.003+.008*t),(2.013,6.25,3.18),.004)
    material('Abrasion',(.475,.184,.042),0,.83)
    material('Burr',(.77,.433,.188),0,.757)
    for level,a in enumerate([.04,-.117,.07,-.063,.021]):
        R=Euler((0,0,a)).to_matrix()
        def pt(x,y,z):
            return R@Vector((x,y,z))+Vector((.031*cos(level*2.1),.037*sin(level*1.84),.15*level))
        def board(name,x,y,z,w,d,h):
            solid(name,pt(x,y,z),(w,d,h),'Pine '+str(rng.randrange(5)),.0064,(0,0,a))
        for x in [-.508,0,.508]:
            board('Runner',x,0,.012,.148,1.043,.024)
            board('Bearer',x,0,.113,.153,1.041,.023)
            for y in [-.43,0,.43]:board('Stringer block',x,y,.062,.14,.149,.077)
        for j in range(5):
            y=(j-2)*.219
            board('Deck slat',0,y,.137,1.197,.132,.026)
            for x in [-.513,0,.513]:
                for side in [-1,1]:
                    cyl('Countersunk nail',pt(x+.011*side,y+.042*side,.15),.0084,.002,'Nail',segments=12)
            for side in [-1,1]:
                dy=rng.uniform(-.064,.061)
                pipe('End check',[(*pt((.594-t)*side,y+dy+.004*sin(t*57),.1501),f)
                    for t,f in [(0,1),(.026,.6),(.072,.25),(.132,.04)]],.0024,'Split')
            for q in range(28):
                x=rng.uniform(-.562,.562)
                yy=y+rng.uniform(-.064,.064)
                size=rng.uniform(.003,.068)
                solid('Grain check',pt(x,yy,.1501),(size,rng.uniform(.001,.004),.0009),rng.choice(['Split','Abrasion','Burr']),0,(0,0,a+rng.uniform(-.061,.064)))
            for i in range(rng.randrange(1,3)):
                x=rng.uniform(-.41,.42)
                dy=rng.uniform(-.043,.043)
                for scale in [1,.58]:
                    pipe('Knot',[pt(x+scale*.027*cos(t*tau/16),y+dy+scale*.009*sin(t*tau/16),.15)
                        for t in range(16)],.0014,'Split',True)


class RoadTrailer(Yard):
    @staticmethod
    def disk(name,x,y,z,diameter,height,mat):
        return None  # The source dry van has no cooling unit.

    @staticmethod
    def box(name,loc,dims,mat,edge=.008,rot=(0,0,0),form=''):
        if name in ('Cooler case','Guard'):return
        if name=='Tandem wheel':
            # The original dry van has two wheel groups and exposed outer sidewalls.
            if loc[0]==4.19:return
            # Offset the entire assembly uniformly. Scaling just the offsets
            # detached the rim from the tire and left daylight at the hub.
            loc=(loc[0]-.417,loc[1]+(.281 if loc[1]>0 else -.281),loc[2])
        if name=='Rub rail' and loc[2]>4:
            dims=(dims[0],.159,.169)
        if name=='Insulated body':edge=.068
        if name=='Bonded seam':dims=(.032,dims[1],.017)
        return Yard.box(name,loc,dims,mat,edge,rot,form)


def trailer():
    for name,c,m,r in [('Zinc',(.292,.311,.344),.698,.472),('Chrome',(.617,.632,.661),.849,.266),
               ('Rubber',(.015,.013,.013),.01,.718),('Tar',(.006,.008,.012),.076,.588),
               ('Slate',(.078,.096,.123),.523,.451),('Stone',(.247,.246,.251),.254,.64),
               ('Enamel',(.656,.019,.005),.261,.348),('Amber',(.977,.321,.015),.22,.324)]:
        material(name,c,m,r)
    grain('Ivory',(.857,.856,.839),(.514,.523,.53),(1.88,1.171,.98),.00051)
    freight.reefer(RoadTrailer(),16.15,2.59)
    for x in [5.073,6.373]:
        cyl('Axle',(x,0,.519),.083,2.48,'Slate',(pi/2,0,0))
        for s in [-1,1]:
            for j in range(8):
                cyl('Lug',(x+.213*cos(j*pi/4),s*1.544,.512+.213*sin(j*pi/4)),.032,.039,'Chrome',(pi/2,0,0))
            solid('Mud flap',(x+.552,s*1.186,.549),(.044,.611,.823),'Rubber')
    for s in [-1,1]:
        for j in range(48):
            x=-7.344+j*.323
            cyl('Roof rivet',(x,1.195*s,4.118),.019,.017,'Chrome',segments=12)
        solid('Roof trim',(.174,1.198*s,4.084),(15.453,.132,.064),'Zinc',.009)
        solid('Drip channel',(.174,1.154*s,4.118),(15.412,.032,.012),'Slate',.004)
        solid('Cap bead',(.174,1.25*s,4.119),(15.412,.024,.019),'Chrome',.005)
        for j in range(6):
            x=-7.28+j*2.984
            solid('Lens mount',(x,1.243*s,4.103),(.209,.106,.046),'Slate',.009)
            solid('Side marker',(x,1.254*s,4.135),(.159,.08,.041),'Amber' if j<5 else 'Enamel',.013)
        solid('Corner casting',(7.842,1.161*s,4.066),(.139,.17,.085),'Zinc',.018)
        for j in range(22):
            solid('Lower tape',(-7.09+j*.69,1.312*s,1.283),(.34,.037,.085),'Ivory' if j%2 else 'Enamel')
    for z in (.397,.786):
        solid('Underride guard',(7.824,0,z),(.14,2.491,.11),'Zinc')
    for s in [-1,1]:
        solid('Guard strut',(7.824,s*.713,.742),(.128,.138,.882),'Slate')
    solid('Front cap',(-7.485,0,2.617),(.094,2.483,2.883),'Ivory',.036)
    solid('Front header',(-7.494,0,4.061),(.114,2.496,.093),'Zinc',.024)
    for side in [-1,1]:
        solid('Corner spine',(-7.49,side*1.185,2.609),(.136,.144,2.88),'Zinc',.026)
        for j in range(7):
            solid('Door marker',(7.926,side*(.199+.144*j),4.082),(.061,.071,.063),'Enamel',.012)
        for x in [5.073,6.373]:
            # Raised tread blocks follow the tire circumference, including
            # the exposed shoulder visible from the overhead camera.
            for j in range(36):
                a=tau*j/36
                for k in range(2):
                    angle=a+k*.063
                    solid('Tread block',(x+.514*sin(angle),side*(1.341+.086*k),.512+.514*cos(angle)),
                          (.066,.072,.024),'Slate' if k else 'Rubber',.005,(0,angle,0))
            solid('Axle hanger',(x,side*.808,1.047),(.531,.126,.289),'Slate',.018)

if __name__=='__main__':
    out=Path(sys.argv[sys.argv.index('--')+1]).resolve()
    out.mkdir(exist_ok=True,parents=True)
    for key,fn,size in [('semitrailer',trailer,752),('pallets',pallet_stack,432)]:
        reset()
        daylight()
        fn()
        bpy.context.scene.cycles.samples=32
        frame(out,key,(0,0,1),roll=pi,size=size,save=True,margin=1.054)
        frame(out,key+'-model',(1,-1.91,1.116),size=456)
