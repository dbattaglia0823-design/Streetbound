"""Validate editor races before they enter the playable world archive."""
import math
import re
import json
from functools import lru_cache
from pathlib import Path

@lru_cache(maxsize=1)
def vehicle_ids():
    data=Path(__file__).resolve().parents[1] / 'data'
    return frozenset(str(car['id'])
        for name in ('player_vehicle_catalog.json','player_vehicle_additions.json')
        for car in json.loads((data/name).read_text(encoding='utf-8'))['vehicles'])

def whole_number(value):
    """Accept exact whole JSON numbers from Godot reloads, not bools/fractions."""
    if type(value) is int:
        return value
    if type(value) is float and math.isfinite(value) and value.is_integer() and abs(value)<=9007199254740991:
        return int(value)
    return None

def loot_fields(data):
    keys = ("loot_min","loot_max","loot_quality","recommended_grade","class_rule","loot_focus","rotation_enabled","series_name","series_step","series_length")
    if any(k in data for k in keys[-3:]):
        title = data.get("series_name")
        step, length = (whole_number(data.get(k)) for k in keys[-2:])
        if (not isinstance(title, str) or title.strip()!=title or not re.fullmatch(r"[A-Za-z0-9 _-]{1,28}", title)
                or None in (step,length) or not 1 <= step <= length <= 16 or length < 2 or data.get("repeatable",True) is not True):
            raise ValueError("Invalid championship stage")
    if data.get("loot_focus","auto") not in ("auto","balanced","drag","drift","rally","escape","engine","turbo","transmission","tires","suspension","nitrous"):
        raise ValueError("Invalid loot focus")
    if type(data.get("rotation_enabled",True)) is not bool:
        raise ValueError("Invalid rotation setting")
    if ("loot_min" in data) != ("loot_max" in data):
        raise ValueError("Part bounds must be paired")
    lo,hi,quality=(whole_number(data.get(k,0)) for k in keys[:3])
    if None in (lo,hi,quality) or not 0 <= lo <= hi <= 4 or abs(quality)>1:
        raise ValueError("Invalid part quantity or quality")
    mode=data.get("class_rule","none")
    if mode not in ("none","stock","current") or (mode!="none" or "recommended_grade" in data) and data.get("recommended_grade") not in ("E","D","C","B","A","S"):
        raise ValueError("Invalid vehicle class")
    return {key:data[key] for key in keys if key in data}


# Race objective trigger geometry is the same optional local-offset polygon
# contract as the native editor and browser. Never simplify authored vertices.
def race_shape(shape, x, y, width, height):
    eps = 1e-6
    def finite(value):
        if type(value) not in (int,float):
            return False
        try:return math.isfinite(value)
        except OverflowError:return False
    if any(not finite(v) for v in (x,y,width,height)) or width<=0 or height<=0:
        raise ValueError("Race trigger center and map bounds must be finite")
    if not isinstance(shape,list) or not 3 <= len(shape) <= 32:
        raise ValueError('Race trigger shape needs 3–32 vertices')
    vertices=[]
    for v in shape:
        if not isinstance(v,list) or len(v)!=2 or any(not finite(k) for k in v):
            raise ValueError('Race trigger vertices need two finite metre offsets')
        dx,dy=v
        if dx*dx+dy*dy>3600:
            raise ValueError('Race trigger vertex outside 60m radius')
        if not 0<=x+dx<width or not 0<=y+dy<height:
            raise ValueError('Race trigger vertex outside map')
        vertices.append([float(dx),float(dy)])

    def cross(a,b,c):
        return (b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0])

    def on_segment(a,b,p):
        return (abs(cross(a,b,p))<=eps
                and min(a[0],b[0])-eps<=p[0]<=max(a[0],b[0])+eps
                and min(a[1],b[1])-eps<=p[1]<=max(a[1],b[1])+eps)

    def intersects(a,b,c,d):
        abc,abd,cda,cdb=cross(a,b,c),cross(a,b,d),cross(c,d,a),cross(c,d,b)
        if ((abc>eps and abd< -eps) or (abc< -eps and abd>eps)) and ((cda>eps and cdb< -eps) or (cda< -eps and cdb>eps)):
            return True
        return on_segment(a,b,c) or on_segment(a,b,d) or on_segment(c,d,a) or on_segment(c,d,b)

    twice_area=0.0
    inside=False
    n=len(vertices)
    for i,a in enumerate(vertices):
        b,c=vertices[(i+1)%n],vertices[(i+2)%n]
        dx,dy=b[0]-a[0],b[1]-a[1]
        length2=dx*dx+dy*dy
        if length2<.0625:
            raise ValueError('Race trigger edge shorter than 0.25m')
        if abs(cross(a,b,c))<=eps and dx*(c[0]-b[0])+dy*(c[1]-b[1])<0:
            raise ValueError('Race trigger edges backtrack or overlap')
        twice_area+=a[0]*b[1]-b[0]*a[1]
        t=max(0.0,min(1.0,-(a[0]*dx+a[1]*dy)/length2))
        px,py=a[0]+dx*t,a[1]+dy*t
        if px*px+py*py<.0625:
            raise ValueError('Race trigger center too close to edge')
        if (a[1]>0)!=(b[1]>0) and a[0]+(b[0]-a[0])*(-a[1])/(b[1]-a[1])>0:
            inside=not inside
        for j in range(i+1,n):
            if j==i+1 or (i==0 and j==n-1):
                continue
            if intersects(a,b,vertices[j],vertices[(j+1)%n]):
                raise ValueError('Race trigger boundary crosses or touches itself')
    if abs(twice_area)<2:
        raise ValueError('Race trigger area below 1 square metre')
    if not inside:
        raise ValueError('Race checkpoint center outside trigger shape')
    return vertices

def authored_races(doc,width,height):
    races=doc.get('races',[])
    if not isinstance(races,list) or len(races)>64:raise ValueError('At most 64 editor races are supported')
    result=[];ids=set()
    for race in races:
        if not isinstance(race,dict):raise ValueError('Invalid editor race')
        identity=race.get('id');mode=race.get('mode');name=race.get('name')
        if not isinstance(identity,str) or not re.fullmatch(r'race-[a-zA-Z0-9_-]{1,50}',identity) or identity in ids:raise ValueError('Invalid/duplicate race ID')
        ids.add(identity)
        if mode not in ('sprint','circuit') or not isinstance(name,str) or not name.strip() or len(name)>80:raise ValueError('Race needs a name and sprint/circuit format')
        kind=race.get('race_kind')
        if kind is not None:
            if kind not in ('point_to_point','circuit','time_trial') or (
                (kind=='circuit') != (mode=='circuit')
            ) or (kind=='time_trial' and race.get('enemy_starts',[])):
                raise ValueError('Race type is inconsistent with its route or rivals')
        points=race.get('points')
        if not isinstance(points,list) or not (3 if mode=='circuit' else 2)<=len(points)<=100:raise ValueError('Race needs a start, finish and required checkpoints')
        clean=[]
        for p in points:
            if not isinstance(p,dict):raise ValueError('Invalid race checkpoint')
            x,y=p.get('x'),p.get('y')
            if any(type(v) not in (int,float) or not math.isfinite(v) for v in (x,y)) or not 0<=x<=width or not 0<=y<=height:raise ValueError('Race checkpoint outside map')
            if clean and math.hypot(x-clean[-1]['x'],y-clean[-1]['y'])<5:raise ValueError('Race checkpoints must be at least 5 m apart')
            layer=p.get('road_layer',0)
            if type(layer) not in (int,float) or layer not in range(-2,3):raise ValueError('Invalid race checkpoint road layer')
            clean.append({'x':float(x),'y':float(y),**({'road_layer':int(layer)} if layer else {}),
                          **({'shape':race_shape(p['shape'],x,y,width,height)} if 'shape' in p else {})})
        entry={'id':identity,'name':name.strip(),'mode':mode,'points':clean}
        if 'signup' in race:
            signup=race['signup']
            if not isinstance(signup,dict) or set(signup)-{'x','y','road_layer','radius','shape'}:
                raise ValueError('Invalid separate race signup')
            x,y=signup.get('x'),signup.get('y')
            layer=signup.get('road_layer',0)
            radius=signup.get('radius',8)
            if any(type(v) not in (int,float) or not math.isfinite(v) for v in (x,y,radius)) or not 0<=x<=width or not 0<=y<=height or not 3<=radius<=30 or type(layer) not in (int,float) or layer not in range(-2,3):
                raise ValueError('Invalid race signup position, radius or layer')
            entry['signup']={'x':float(x),'y':float(y),'radius':float(radius),**({'road_layer':int(layer)} if layer else {}),**({'shape':race_shape(signup['shape'],x,y,width,height)} if 'shape' in signup else {})}
        if kind is not None:entry['race_kind']=kind
        for key,low,high,default in [('laps',1,20,1),('checkpoint_radius',4,60,16),('start_radius',3,30,8),('time_limit',0,7200,0)]:
            value=race.get(key,default)
            if type(value) not in (int,float) or not math.isfinite(value) or not low<=value<=high:raise ValueError('Invalid race setting: '+key)
            if key=='laps' and value!=int(value):raise ValueError('Race laps must be a whole number')
            entry[key]=int(value) if key=='laps' else float(value)
        formation=race.get('formation','single_file')
        if formation not in ('single_file','side_by_side','staggered'):raise ValueError('Invalid grid formation')
        player=race.get('player_start')
        enemies=race.get('enemy_starts',[])
        if not isinstance(enemies,list) or len(enemies)>10:raise ValueError('Race grid allows at most ten rivals')
        def slot(value):
            if not isinstance(value,dict) or any(type(value.get(k)) not in (int,float) or not math.isfinite(value[k]) for k in ('x','y','rotation')):raise ValueError('Invalid race grid slot')
            x,y,rotation=value['x'],value['y'],value['rotation']
            if not 0<=x<=width or not 0<=y<=height or abs(rotation)>360:raise ValueError('Race grid slot outside world')
            return {'x':float(x),'y':float(y),'rotation':float(rotation)}
        if player is not None or enemies:
            if player is None:raise ValueError('Rivals need a player start slot')
            starts=[slot(player)]+[slot(enemy) for enemy in enemies]
            def separated(a,b):
                pa=(a['x'],a['y']);pb=(b['x'],b['y'])
                aa=math.radians(a['rotation']);ab=math.radians(b['rotation'])
                fa=(math.cos(aa),math.sin(aa));fb=(math.cos(ab),math.sin(ab))
                axes=[fa,(-fa[1],fa[0]),fb,(-fb[1],fb[0])]
                for ax in axes:
                    da=abs(ax[0]*fa[0]+ax[1]*fa[1])*1.1+abs(ax[0]*-fa[1]+ax[1]*fa[0])*2.3
                    db=abs(ax[0]*fb[0]+ax[1]*fb[1])*1.1+abs(ax[0]*-fb[1]+ax[1]*fb[0])*2.3
                    if abs((pb[0]-pa[0])*ax[0]+(pb[1]-pa[1])*ax[1])>=da+db+0.6:return True
                return False
            for i in range(len(starts)):
                for j in range(i):
                    if not separated(starts[i],starts[j]):raise ValueError('Race grid vehicles overlap')
            entry.update({'player_start':starts[0],'enemy_starts':starts[1:],'formation':formation})
        elif 'formation' in race:
            entry['formation']=formation
        category=race.get('category','street')
        difficulty=race.get('difficulty','rookie')
        if category not in ('street','circuit','time_trial','championship','challenge'):
            raise ValueError('Invalid race category')
        if difficulty not in ('rookie','amateur','pro','elite'):
            raise ValueError('Invalid race difficulty')
        if type(race.get('repeatable',True)) is not bool:
            raise ValueError('Race repeatability must be boolean')
        for field,lowest,highest in (
            ('required_player_level',1,100),('required_car_level',1,50),
            ('first_win_reward_cash',0,1000000),('first_win_reward_player_xp',0,100000),
            ('first_win_reward_car_xp',0,100000),
            ('race_heat',0,5),('escape_time_limit',30,300),
            ('entry_fee',0,50000),('underground_rep_reward',0,30),
            ('required_underground_rep',0,100000)):
            amount=whole_number(race.get(field,lowest))
            if type(amount) is not int or not lowest<=amount<=highest:
                raise ValueError('Invalid race progression: '+field)
            if field in race:entry[field]=amount
        if entry.get('race_heat',0)==0 and entry.get('underground_rep_reward',0)>0:
            raise ValueError('Underground reputation requires an illegal race')
        for field in ('prerequisite_races','required_vehicle_ids'):
            choices=race.get(field,[])
            if not isinstance(choices,list) or len(choices)>(16 if field=='prerequisite_races' else 128) or (
                any(not isinstance(value,str) for value in choices) or len(choices)!=len(set(choices))):
                raise ValueError('Invalid '+field)
            if field=='required_vehicle_ids' and any(value not in vehicle_ids() for value in choices):
                raise ValueError('Race references an unknown vehicle')
            if field=='prerequisite_races' and (
                    race['id'] in choices or any(not value.startswith('race-') for value in choices)):
                raise ValueError('Invalid race prerequisite')
            if field in race:entry[field]=choices
        for field in ('category','difficulty','repeatable'):
            if field in race:entry[field]=race[field]
        pool=race.get('opponent_pool',[])
        if not isinstance(pool,list) or len(pool)>len(vehicle_ids()) or any(
            not isinstance(car,str) or car not in vehicle_ids() for car in pool
        ) or len(pool)!=len(set(pool)):
            raise ValueError('Race opponent pool must contain unique IDs from the current vehicle catalog')
        if 'opponent_pool' in race:entry['opponent_pool']=pool
        for key,maximum in [('reward_cash',1000000),('reward_player_xp',100000),('reward_car_xp',100000)]:
            amount=whole_number(race.get(key,0))
            if type(amount) is not int or not 0<=amount<=maximum:
                raise ValueError('Invalid race reward: '+key)
            if key in race:entry[key]=amount
        custom=race.get('multiplayer_reward_custom',False)
        if type(custom) is not bool:
            raise ValueError('Multiplayer prize override must be a boolean')
        if 'multiplayer_reward_custom' in race:
            entry['multiplayer_reward_custom']=custom
        for key,maximum in [('multiplayer_reward_cash',9007199254740991),
                            ('multiplayer_reward_player_xp',9007199254740991),
                            ('multiplayer_reward_car_xp',9007199254740991),
                            ('multiplayer_reward_part_chance',100)]:
            if custom and key not in race:
                raise ValueError('Custom multiplayer prizes require '+key)
            if key in race:
                amount=whole_number(race[key])
                if type(amount) is not int or not 0<=amount<=maximum:
                    raise ValueError('Invalid multiplayer prize: '+key)
                entry[key]=amount
        entry.update(loot_fields(race))
        contest=race.get("competition","standard")
        if contest not in ("standard","drift","elimination","offroad","rally"):
            raise ValueError("Invalid competition")
        if contest=="drift" and race.get("enemy_starts") or contest=="elimination" and not race.get("enemy_starts"):
            raise ValueError("Drift requires a solo grid, elimination requires rivals")
        if "competition" in race:entry["competition"]=contest
        for field,lower,upper in (("drift_from",0,99),("drift_to",1,100),("drift_goal",100,1000000),("cut_seconds",10,300)):
            if field in race:
                value=whole_number(race[field])
                if value is None or not lower<=value<=upper:raise ValueError("Invalid "+field)
                entry[field]=value
        if entry.get("drift_from",0)>=entry.get("drift_to",100):raise ValueError("Empty drift zone")
        result.append(entry)
    graph={race['id']:race for race in result}
    for race in result:
        for prerequisite in race.get('prerequisite_races',[]):
            if prerequisite not in graph:
                raise ValueError('Race prerequisite references unknown event: '+prerequisite)
    visiting=set()
    visited=set()
    def visit(identity):
        if identity in visiting:raise ValueError('Race prerequisites form a cycle')
        if identity in visited:return
        visiting.add(identity)
        for prerequisite in graph[identity].get('prerequisite_races',[]):visit(prerequisite)
        visiting.remove(identity)
        visited.add(identity)
    for identity in graph:visit(identity)
    return result
