"""Contiguous real Crown retail properties inspired by the player's saved map.

The existing parking prop remains the *striped stall zone*, while its paved
parcel continues under the adjacent building. That is deliberately not an
oversized parking prop whose stalls or parked cars appear beneath a collider.
All original site identities, legal access throats and marker positions stay
fixed. The narrow fitted facade clearance protects both curb and collider.
"""
from __future__ import annotations
from collections import defaultdict
from build_crown_harbor import center,shape,rect_cells
from haven_parking_layout import add,mul,sub,dot,norm,perp,separated
from haven_commercial_access import gap

FACADE_GAP=.85
PAD_MARGIN=.40


def commercial_parcels(world):
    """Mutate only named-site buildings, their short detached walks and pads."""
    props={p['id']:p for p in world['props']}
    solids=defaultdict(list)
    for p in world['props']:
        if p['type'] in ('building','house','garage','gas_station','warehouse','parking'):
            hull=shape(p)
            for cell in rect_cells(hull,2):solids[cell].append((p['id'],hull))
    changed=[];removed=set()
    for key,p in sorted(props.items()):
        prefix='prop-ch-site-'
        if not key.startswith(prefix):continue
        name=key.removeprefix(prefix)
        lot=props['prop-ch-lot-'+name]
        # Long rows parallel to the facade, with only two curb-side banks
        # on the 28m short dimension, a wide central aisle and a reserved
        # drive-in opening. Do not generate interior rows across the wide
        # 42–52m dimension of these specific commercial properties.
        lot['stallDirection']='vertical'
        walk=props['prop-ch-walk-site-'+name]
        lh=shape(lot);bh=shape(p);n=norm(sub(center(p),center(lot)));u=perp(n)
        lot_back=max(dot(z,n) for z in lh)
        front=min(dot(z,n) for z in bh)
        # Move the fitted facade, not the padded artwork or entire parking
        # zone. Preserving >=.8m satisfies the car/lot clearance invariant.
        shift=front-lot_back-FACADE_GAP
        assert 0<shift<6,(key,shift)
        at=sub(center(p),mul(n,shift));p.update(x=round(at[0],3),y=round(at[1],3))
        bh=shape(p)
        assert .848<=gap(bh,lh)<=.852,(name,gap(bh,lh))
        # One common real paved property incorporates the original lot and
        # whole building footprint. Stripes are constrained to lh by the
        # ParkingAccess layout generator, not to this region.
        lo=min(dot(z,u) for z in lh)-PAD_MARGIN;hi=max(dot(z,u) for z in lh)+PAD_MARGIN
        dlo=min(dot(z,u) for z in bh)-PAD_MARGIN;dhi=max(dot(z,u) for z in bh)+PAD_MARGIN
        a=min(dot(z,n) for z in lh);b=max(dot(z,n) for z in bh)+PAD_MARGIN
        # A real lot plus a smaller back-of-house parcel, with a stepped
        # boundary instead of paving unrelated land across the full width.
        local=((lo,a),(hi,a),(hi,lot_back),(dhi,lot_back),(dhi,b),(dlo,b),(dlo,lot_back),(lo,lot_back))
        basis=lambda pts:tuple(add(mul(u,x),mul(n,y)) for x,y in pts)
        pad=basis(local)
        parts=(basis(((lo,a),(hi,a),(hi,lot_back),(lo,lot_back))),basis(((dlo,lot_back),(dhi,lot_back),(dhi,b),(dlo,b))))
        # Do not pave some unrelated building's parcel or parking stall.
        neighbors={v for cell in rect_cells(pad,2) for v in solids[cell]}
        for identity,h in neighbors:
            if identity in (key,lot['id']):continue
            if any(not separated(piece,h,0.0) for piece in parts):raise ValueError(('commercial parcel overlap',key,identity))
        world['regions'].append({'id':'region-commercial-parcel-'+name,'name':p['name']+' continuous parking property','biome':'asphalt','drawOrder':-1,
                                 'points':[{'x':round(x,3),'y':round(y,3)} for x,y in pad]})
        removed.add(walk['id']);changed.append(key)
    assert len(changed)==22,len(changed)
    world['props']=[p for p in world['props'] if p['id'] not in removed]
    return {'sites':len(changed),'removed_detached_walks':len(removed),'site_ids':changed}
