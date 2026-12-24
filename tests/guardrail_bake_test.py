#!/usr/bin/env python3
"""Prove native guardrail paths survive the Morrow production scenery importer.

Guardrail bodies are built by Godot from the preserved path. They must NOT
become giant rectangular scenery collision around their overall bounding box.
"""
import copy
import math
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from authored_map_import import _authoring_props  # noqa: E402
from road_auto_guardrails import props_for, set_auto_guardrails
from world_release_audit import structural_audit

SAMPLE = {
    "id": "prop-guardrail-fixture-1",
    "name": "Solid roadside guardrail",
    "type": "guardrail",
    "assetId": "",
    "x": 200.0,
    "y": 300.0,
    "rotation": 0,
    "scale": 1.0,
    "assetSize": [120.65, 40.65],
    "guardrailWidth": 0.65,
    "guardrailPoints": [[-60.0, -20.0], [0.0, -20.0], [60.0, 20.0]],
}


def bake(source):
    return _authoring_props({"props": [source]}, 800, 800)


def expect_invalid(source, reason):
    try:
        bake(source)
    except (ValueError, TypeError):
        return
    raise AssertionError(f"Invalid guardrail was accepted: {reason}")


def main():
    rail = bake(SAMPLE)[0]
    assert rail["kind"] == "guardrail"
    assert rail["authoring_id"] == SAMPLE["id"]
    assert rail["guardrail_points"] == SAMPLE["guardrailPoints"]
    assert rail["guardrail_width"] == 0.65
    assert rail["guardrail_scale"] == [1, 1]
    assert rail["radius"] == 0 and rail["solid"] is False, (
        "Guardrails use per-path hitboxes, not the huge prop bounding box"
    )
    assert len(bake(SAMPLE)) == 1
    assert "guardrail_layers" not in rail
    for layers in ([0],[1],[2],[0,1],[1,2]):
        graded=bake(dict(SAMPLE,guardrailLayers=layers))[0]
        assert graded["guardrail_layers"]==layers and graded["guardrail_points"]==rail["guardrail_points"]
        assert graded["solid"] is False and graded["radius"]==0
        archive={"chunks":{"1,1":{"props":[0]}},"chunk_size":192,"roads":[],"segments":[],"props":[graded]}
        assert structural_audit(archive)["error_count"]==0
        for bad in ([],[0,2],[1,1],[1,0],[-1],[3],[0,1,2],[True],["1"],[.5]):
            expect_invalid(dict(SAMPLE,guardrailLayers=bad),bad)
            invalid=copy.deepcopy(archive)
            invalid["props"][0]["guardrail_layers"]=bad
            assert structural_audit(invalid)["error_count"]>0
        invalid=copy.deepcopy(archive)
        invalid["props"][0]["kind"]="building"
        assert structural_audit(invalid)["error_count"]>0
    expect_invalid(dict(SAMPLE,type="building",guardrailLayers=[1]),"non-rail grade")
    artwork=bake(dict(SAMPLE,guardrailLayers=[0],guardrailArtLayer=1))[0]
    assert artwork["guardrail_layers"]==[0] and artwork["guardrail_art_layer"]==1
    for patch in ({"guardrailArtLayer":1},{"guardrailLayers":[0],"guardrailArtLayer":2},
                  {"guardrailLayers":[1],"guardrailArtLayer":0},{"guardrailLayers":[2],"guardrailArtLayer":3},
                  {"guardrailLayers":[0],"guardrailArtLayer":True}):
        expect_invalid(dict(SAMPLE,**patch),"invalid artwork level")
    archive={"chunks":{"1,1":{"props":[0]}},"chunk_size":192,"roads":[],"segments":[],"props":[artwork]}
    assert structural_audit(archive)["error_count"]==0
    archive["props"][0]["guardrail_art_layer"]=2
    assert structural_audit(archive)["error_count"]>0

    scaled = copy.deepcopy(SAMPLE)
    scaled.update(scale=1.5, scaleX=0.8, scaleY=1.2, rotation=35)
    transformed = bake(scaled)[0]
    assert transformed["guardrail_scale"] == [1.5 * 0.8, 1.5 * 1.2]
    assert math.isclose(transformed["angle"], math.radians(35))
    for name, patch in (
        ("too wide", {"guardrailWidth": 4.0}),
        ("too narrow", {"guardrailWidth": 0.2}),
        ("outside overhang bounds", {"x": -400}),
        ("nonfinite point", {"guardrailPoints": [[-60, -20], [float("nan"), 0]]}),
        ("duplicate points", {"guardrailPoints": [[0, 0], [0.1, 0.1]]}),
        ("only one point", {"guardrailPoints": [[0, 0]]}),
    ):
        candidate = copy.deepcopy(SAMPLE)
        candidate.update(patch)
        expect_invalid(candidate, name)
    road=dict(id=0,width=10,points=[[100,300],[700,300]])
    set_auto_guardrails(road,{"autoGuardrails":{"left":[10,90],"right":[0,25]}})
    crossing=dict(id=1,width=10,points=[[400,100],[400,500]])
    j=dict(p=[400,300],radius=12)
    auto=props_for([road,crossing],[j],800,800)
    assert auto and len(_authoring_props({"props":auto},800,800))==len(auto)
    left=[p for p in auto if "-left-" in p["id"]]
    right=[p for p in auto if "-right-" in p["id"]]
    assert left and right
    for p in left+right:
        pts=[(p["x"]+x,p["y"]+y) for x,y in p["guardrailPoints"]]
        assert all(abs(x-400)>12 for x,y in pts)
        assert all(y<300 and 160<=x<=640 for x,y in pts) if p in left else all(y>300 and 100<=x<=250 for x,y in pts)
        assert not any(min(a[0],b[0])<400<max(a[0],b[0]) for a,b in zip(pts,pts[1:]))
    assert len(props_for([dict(road,autoGuardrails={})],[j],800,800))==0
    elevated=dict(crossing,elevation={"start_layer":1,"end_layer":1})
    assert any(abs(p["x"]+x-400)<2 for p in props_for([road,elevated],[],800,800) for x,y in p["guardrailPoints"])
    # Legacy two-element intervals retain the original 1.5 m center offset.
    old=dict(road,autoGuardrails={"left":[10,90]})
    assert all(math.isclose(p["y"]+y,293.0,abs_tol=.001) for p in props_for([old],[],800,800) for x,y in p["guardrailPoints"])
    custom=dict(road)
    set_auto_guardrails(custom,{"autoGuardrails":{"left":[10,90,0],"right":[10,90,25]}})
    rails=props_for([custom],[],800,800)
    assert any("-left-" in p["id"] for p in rails) and any("-right-" in p["id"] for p in rails)
    for p in rails:
        expected=300-5.5-.325 if "-left-" in p["id"] else 300+5.5+.325+25
        assert all(math.isclose(p["y"]+y,expected,abs_tol=.001) for x,y in p["guardrailPoints"])
    for gap in (-1,101,float("nan")):
        try:
            set_auto_guardrails({},{"autoGuardrails":{"left":[0,100,gap]}})
        except ValueError:
            pass
        else:
            raise AssertionError("Invalid gap accepted")
    # A right-angle corner on a single road must not be split by the
    # distance between offset samples. Both zero and wide gaps stay solid.
    for gap in (0, 1.175, 12):
        corner=dict(id=10,width=10,points=[[100,200],[300,200],[300,500]],
                    autoGuardrails={"left":[0,100,gap],"right":[0,100,gap]})
        result=props_for([corner],[],800,800,1.0)
        assert result
        for side in ("left","right"):
            runs=[[(p["x"]+x,p["y"]+y) for x,y in p["guardrailPoints"]]
                  for p in result if f"-{side}-" in p["id"]]
            assert runs and all(math.dist(a[-1],b[0])<.001 for a,b in zip(runs,runs[1:])), (gap,side,runs)
            assert math.isclose(runs[0][0][0],100,abs_tol=.001)
            assert math.isclose(runs[-1][-1][1],500,abs_tol=.001)
        assert len(_authoring_props({"props":result},800,800))==len(result)
    # Use a real quadratic bend between two independently authored roads.
    a=dict(id=20,width=10,points=[[100,200],[300,200]],autoGuardrails={"left":[0,100,0],"right":[0,100,0]})
    b=dict(id=21,width=10,points=[[300,200],[300,500]],autoGuardrails={"left":[0,100,0],"right":[0,100,0]})
    bend_path=[[(1-t)**2*270+2*t*(1-t)*300+t*t*300,
                (1-t)**2*200+2*t*(1-t)*200+t*t*230] for t in (i/24 for i in range(25))]
    bend=dict(p=[300,200],radius=40,continuous_bend=True,bend_path=bend_path,
              approaches=[dict(road=20,side=-1,station=170),dict(road=21,side=1,station=30)])
    joined=props_for([a,b],[bend],800,800,1.0)
    for side in ("left","right"):
        runs=[[(p["x"]+x,p["y"]+y) for x,y in p["guardrailPoints"]]
              for p in joined if f"-{side}-" in p["id"]]
        assert runs and all(math.dist(x[-1],y[0])<.001 for x,y in zip(runs,runs[1:])), side
        assert math.isclose(runs[0][0][0],100,abs_tol=.001)
        assert math.isclose(runs[-1][-1][1],500,abs_tol=.001)
    assert len(_authoring_props({"props":joined},800,800))==len(joined)
    partial=dict(b,autoGuardrails={"left":[20,100,0]})
    separate=props_for([a,partial],[bend],800,800,1.0)
    assert not any(min(y+p["y"] for x,y in p["guardrailPoints"])<200 and
                   max(y+p["y"] for x,y in p["guardrailPoints"])>260
                   for p in separate)
    print("GUARDRAIL PRODUCTION BAKE: PASS (geometry, scale, independent collision, invalid paths)")


if __name__ == "__main__":
    main()
