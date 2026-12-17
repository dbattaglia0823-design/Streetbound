"""Validate playable marker metadata and linked authored races for production archives."""
import math
import re
if __package__:
    from .authored_races import loot_fields
else:
    from authored_races import loot_fields

KINDS={'player_spawn','home','garage','dealership','mission','fast_travel',
       'traffic_spawn','arrested_spawn','fuel','checkpoint','race_start','finish','custom',
       'contract','contract_dropoff','contract_contact','robbery_target'}

def validate_markers(markers,races,dealers,width,height):
    if not isinstance(markers,list) or len(markers)>400:
        raise ValueError('Invalid game marker list')
    stages=list(races)
    races={r['id'] for r in races}
    dealers={d['id'] for d in dealers}
    spawns=0
    seen=set()
    result=[]
    for marker in markers:
        if not isinstance(marker,dict) or marker.get('type') not in KINDS:
            raise ValueError('Unknown map marker')
        if not isinstance(marker.get('id'),str) or marker['id'] in seen:
            raise ValueError('Duplicate marker ID')
        seen.add(marker['id'])
        if marker['type']=='player_spawn':spawns+=1
        if not isinstance(marker.get('name',''),str) or len(marker.get('name',''))>120:
            raise ValueError('Invalid marker name')
        for field,bound in (('x',width),('y',height)):
            at=marker.get(field)
            if type(at) not in (int,float) or not math.isfinite(at) or not 0<=at<=bound:
                raise ValueError('Invalid marker position')
        info=marker.get('properties',{})
        layer=info.get('road_layer',0) if isinstance(info,dict) else 0
        if type(layer) not in (int,float) or layer not in range(-2,3):raise ValueError('Invalid marker road layer')
        if layer and marker['type'] not in ('contract','contract_contact','contract_dropoff','robbery_target','race_start','checkpoint','finish','mission','custom'):raise ValueError('Marker type requires ground level')
        if not isinstance(info,dict):raise ValueError('Marker properties must be an object')
        if info.get('editor_shape','circle') not in ('circle','square','diamond','triangle','cross'):raise ValueError('Invalid marker symbol')
        if 'speed_gate_mph' in info:
            speed = info['speed_gate_mph']
            if marker['type'] != 'custom' or type(speed) not in (float,int) or not math.isfinite(speed) or not 20 <= speed <= 250 or speed != int(speed):
                raise ValueError("Speed gates require a custom marker and 20 to 250 whole mph")
        if not isinstance(info.get('description',''),str) or len(info.get('description',''))>500:
            raise ValueError('Invalid marker help text')
        for key,collection in (('race_id',races),('required_race',races),('dealer_id',dealers)):
            target=info.get(key,'')
            if not isinstance(target,str) or len(target)>100 or target and target not in collection:
                raise ValueError('Marker references missing '+key)
        if 'dealer_inventory' in info:
            stock=info['dealer_inventory']
            if (marker['type']!='dealership' or info.get('dealer_id') or not isinstance(stock,list)
                or len(stock)>1000 or any(not isinstance(v,str) or not v or len(v)>100 for v in stock)
                or len(set(stock))!=len(stock)):
                raise ValueError('Invalid marker dealership inventory')
        if type(info.get('enabled',True)) is not bool:
            raise ValueError('Invalid marker enabled flag')
        if 'garage_requires_purchase' in info and (marker['type']!='garage' or type(info['garage_requires_purchase']) is not bool):
            raise ValueError('Invalid garage purchase requirement')
        if 'garage_tier' in info and (marker['type']!='garage' or info['garage_tier'] not in ('starter','street','performance','underground','headquarters')):
            raise ValueError('Invalid garage tier')
        if 'garage_default' in info and (marker['type']!='garage' or type(info['garage_default']) is not bool):
            raise ValueError('Invalid starter garage flag')
        if 'garage_required_level' in info:
            level=info['garage_required_level']
            if marker['type']!='garage' or type(level) not in (int,float) or not math.isfinite(level) or level!=int(level) or not 1<=level<=100:
                raise ValueError('Invalid garage level')
        if info.get('garage_default',False) and (not info.get('enabled',True) or info.get('garage_requires_purchase',False) or 'garage_price' in info or info.get('garage_required_level',1)!=1 or info.get('required_race')):
            raise ValueError('Starter garage must be enabled, free and level one')
        if info.get('garage_requires_purchase',False) and 'garage_price' not in info:
            raise ValueError('Purchasable garage needs a price')
        if 'garage_price' in info:
            price=info['garage_price']
            if marker['type']!='garage' or type(price) not in (int,float) or not math.isfinite(price) or price!=int(price) or not 1<=price<=1000000000:
                raise ValueError('Invalid garage price')
        radius=info.get('radius_m',12)
        weight=info.get('traffic_weight',3)
        if type(radius) not in (int,float) or not math.isfinite(radius) or not 4<=radius<=50:
            raise ValueError('Invalid marker radius')
        # Godot's JSON round-trip can serialize whole-number priorities as
        # floats (e.g. 3.0). Match the native and browser validators while
        # rejecting fractional, non-finite, boolean and out-of-range values.
        if type(weight) not in (int,float) or not math.isfinite(weight) or not 1<=weight<=10 or weight!=int(weight):
            raise ValueError(f"Invalid marker traffic priority on {marker['id']} ({marker.get('name','')}): {weight!r}; expected a whole number from 1 to 10")
        result.append(marker)
        if sum(m.get("type")=="garage" and m.get("properties",{}).get("garage_default",False) for m in result)>1:
            raise ValueError("Only one starter garage may be configured")
    if spawns>1:raise ValueError('Only one player spawn is supported')
    by_id={m['id']:m for m in result}
    def linked(origin,identity,kind):
        target=by_id.get(identity) if isinstance(identity,str) else None
        if target is None or target['type']!=kind:
            raise ValueError('Contract references missing '+kind)
        distance=math.hypot(origin['x']-target['x'],origin['y']-target['y'])
        if not 100<=distance<=15000:
            raise ValueError('Contract location must be 100–15000 m away')
        return target
    kinds={'courier','smuggling','getaway','robbery'}
    limits={'cash':(0,10000),'player_xp':(0,1500),'car_xp':(0,1200),
            'underground_rep':(0,30),'required_player_level':(1,100),
            'required_underground_rep':(0,100000),'time_limit_seconds':(60,900),
            'wanted_level':(0,5),'robbery_hold_seconds':(3,30),'arrival_radius_m':(6,30)}
    for marker in result:
        info=marker.get('properties',{})
        kind=marker['type']
        if 'contract_kind' in info and (not isinstance(info['contract_kind'],str) or info['contract_kind'] not in kinds):
            raise ValueError('Invalid contract kind')
        if kind=='contract' and info.get('destination_marker_id'):
            linked(marker,info['destination_marker_id'],'contract_dropoff')
        if 'contact_style' in info and info['contact_style'] not in ('street','business','mechanic','casual','racing'):
            raise ValueError('Invalid contact style')
        for field,maximum in [('contact_role',60),('contact_greeting',180),('contact_bio',240)]:
            if field in info and (not isinstance(info[field],str) or len(info[field])>maximum):
                raise ValueError('Invalid contact field '+field)
        if 'offers' in info and kind!='contract_contact':
            raise ValueError('Only contract contacts can offer jobs')
        if kind!='contract_contact':
            continue
        offers=info.get('offers',[])
        if not isinstance(offers,list) or len(offers)>8:
            raise ValueError('Invalid contact offers')
        job_ids=set()
        for offer in offers:
            if not isinstance(offer,dict):
                raise ValueError('Invalid contract offer')
            identity=offer.get('id')
            if not isinstance(identity,str) or not re.fullmatch(r'[A-Za-z_][A-Za-z0-9_]{0,55}',identity) or identity in job_ids:
                raise ValueError('Invalid or duplicate contract ID')
            job_ids.add(identity)
            title=offer.get('title')
            if not isinstance(title,str) or not title.strip() or len(title)>80:
                raise ValueError('Invalid contract title')
            if not isinstance(offer.get('description',''),str) or len(offer.get('description',''))>400:
                raise ValueError('Invalid contract briefing')
            loot_fields(offer)
            stages.append(offer)
            if offer.get('kind') not in tuple(kinds) or offer.get('difficulty','rookie') not in ('rookie','amateur','pro','elite'):
                raise ValueError('Invalid job type or difficulty')
            if type(offer.get('repeatable',True)) is not bool:
                raise ValueError('Invalid repeatability')
            prerequisite=offer.get('required_race_id','')
            if not isinstance(prerequisite,str) or prerequisite and prerequisite not in races:
                raise ValueError('Missing race prerequisite')
            for field,(low,high) in limits.items():
                if field in offer:
                    value=offer[field]
                    if type(value) not in (int,float) or not math.isfinite(value) or value!=int(value) or not low<=value<=high:
                        raise ValueError('Invalid contract setting '+field)
            drop=linked(marker,offer.get('destination_marker_id'),'contract_dropoff')
            if offer['kind']=='robbery':
                ids=offer.get('robbery_marker_ids',[offer.get('robbery_marker_id')])
                if (not isinstance(ids,list) or not 1<=len(ids)<=16 or
                    any(not isinstance(i,str) or not i or len(i)>120 for i in ids) or
                    len(set(ids))!=len(ids) or
                    ('robbery_marker_ids' in offer and 'robbery_marker_id' in offer and offer['robbery_marker_id']!=ids[0])):
                    raise ValueError('Invalid robbery location pool')
                for target_id in ids:
                    target=by_id.get(target_id)
                    if target is None or target['type']!='robbery_target':
                        raise ValueError('Missing robbery target')
                    if min(math.hypot(marker['x']-target['x'],marker['y']-target['y']),
                           math.hypot(drop['x']-target['x'],drop['y']-target['y']))<100:
                        raise ValueError('Robbery locations must be separated by 100 m')
            elif offer.get('robbery_marker_id') or 'robbery_marker_ids' in offer:
                raise ValueError('Only robberies use robbery targets')
    validate_series(stages)
    return result


def validate_series(stages):
    """Only a full bake sees both job offers and races. Allow alternative routes."""
    groups = {}
    for event in stages:
        if "series_name" not in event:
            continue
        loot_fields(event)
        key = event["series_name"]
        length, present = groups.setdefault(key, (int(event["series_length"]), set()))
        if length != event["series_length"]:
            raise ValueError(f"Inconsistent championship length for {key}")
        present.add(int(event["series_step"]))
    for key, (length, present) in groups.items():
        missing = sorted(set(range(1,length+1)) - present)
        if missing:
            raise ValueError(f"Missing stages {missing} for {key}")
