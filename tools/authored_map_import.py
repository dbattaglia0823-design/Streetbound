"""Validate authored road/terrain/scenery fields for the shared map compiler."""
import math
import re
from pathlib import Path
from project_asset_catalog import building_file, asset_id, resolve_asset
from world_release_audit import valid_guardrail_layers, valid_guardrail_art_layer
ROOT = Path(__file__).resolve().parents[1]
BASE_WIDTH, BASE_HEIGHT = 24000, 24000

KIND_TO_CLASS = {
    "local": "city", "arterial": "city", "highway": "highway",
    "rural": "country", "mountain": "mountain", "track": "track",
    "driveway": "service", "gravel": "service", "alley": "alley", "onramp": "onramp", "railway": "railway",
}
CLASS_TO_KIND = {
    "city": "local", "highway": "highway", "country": "rural",
    "mountain": "mountain", "track": "track", "service": "driveway", "street": "driveway", "alley": "alley", "onramp": "onramp", "railway": "railway",
}
def set_junction_style(road, entry, existing=False):
    # The optional road-attached sidewalk width is in world metres per side.
    if "sidewalkWidth" in entry:
        width = entry["sidewalkWidth"]
        if type(width) not in (int,float) or not math.isfinite(width) or not 0 <= width <= 8:
            raise ValueError("Invalid road sidewalk width (0–8 m)")
        road["sidewalk_width_m"] = float(width)
    else:
        road.pop("sidewalk_width_m", None)
    if entry.get("roadClass") == "railway":
        profile = entry.get("elevation", {})
        if any(profile.get("point_layers", [profile.get("start_layer",0),profile.get("end_layer",0)])) or entry.get("jump") or entry.get("autoGuardrails") or any(entry.get(k,"auto")=="merge" for k in ("junctionStart","junctionEnd")):
            raise ValueError("Railway requires a ground-level path without road structures")
    style = entry.get("junctionStyle", "rounded")
    if style not in ("rounded", "square"):
        raise ValueError("Invalid intersection corner style")
    if style == "square": road["junctionStyle"] = style
    else: road.pop("junctionStyle", None)
    if entry.get("roadClass") in ("street", "service"):
        # Legacy driveway kind already identifies a Street. Do not add metadata to an untouched archive.
        if not existing or road.get("kind") not in ("driveway", "gravel"):
            road["street_access"] = True
    else: road.pop("street_access", None)

PALETTES = {
    "grass": "a3b789", "forest": "718d70", "mountain": "9baba0",
    "rock": "9baba0", "beach": "e3d4aa", "ocean": "82b5b5",
    "lake": "82b5b5", "city": "a7ada8", "desert": "d2bb91",
    "farmland": "b4bd8a", "gravel": "827e70", "dirt": "795b3d", "asphalt": "737776",
}
LOOSE = {"DIRT", "GRAVEL", "SAND"}


def length(a, b):
    return math.hypot(a[0] - b[0], a[1] - b[1])


TERRAIN_OVERHANG_M = 24000.0
SCENERY_OVERHANG_M = 350.0


def _polygon_points(raw, width=BASE_WIDTH, height=BASE_HEIGHT, *, rounded=True):
    if not isinstance(raw, list) or not 3 <= len(raw) <= 180:
        raise ValueError("Terrain polygon requires 3-180 points")
    result = []
    for p in raw:
        if not isinstance(p, dict):
            raise ValueError("Invalid terrain point")
        x, y = p.get("x"), p.get("y")
        if not all(isinstance(v, (float, int)) and math.isfinite(v) for v in (x, y)):
            raise ValueError("Invalid terrain coordinate")
        if not -TERRAIN_OVERHANG_M <= x <= width + TERRAIN_OVERHANG_M or not -TERRAIN_OVERHANG_M <= y <= height + TERRAIN_OVERHANG_M:
            raise ValueError("Terrain coordinate exceeds 24 km overhang")
        result.append([round(float(x), 3), round(float(y), 3)] if rounded else [float(x),float(y)])
    return result


# Strict source-type mapping: only validated editor props are added to the
# procedural world, never arbitrary runtime objects or client-provided flags.
EDITOR_PROP_STYLES = {
    "stunt_ramp": ("stunt_ramp", (5.0,8.0),False),
    "sidewalk": ("sidewalk", (3.0,10.0),False),
    "guardrail": ("guardrail", (0.65,10.0),False),
    "oak": ("tree", (7.0, 7.0), False),
    "pine": ("pine", (7.0, 7.0), False),
    "palm": ("palm", (6.5, 6.5), False),
    "bush": ("bush", (2.5, 2.5), False),
    "rock": ("rock", (3.0, 2.5), True),
    "boulder": ("rock", (4.5, 3.4), True),
    "house": ("house", (12.0, 17.0), True),
    "building": ("building", (22.0, 29.0), True),
    "warehouse": ("warehouse", (28.0, 37.0), True),
    "industrial_prop": ("industrial_prop", (4.0, 4.0), True),
    "road_prop": ("road_prop", (3.0, 3.0), True),
    "ground_decal": ("ground_decal", (4.0, 4.0), False),
    "garage": ("garage", (20.0, 21.0), True),
    "gas_station": ("fuel", (18.0, 17.0), True),
    "streetlight": ("lamp", (1.3, 1.3), False),
    "sign": ("sign", (1.6, 1.4), False),
    "barrier": ("barrier", (3.0, 1.0), True),
    "parking": ("lot", (38.0, 28.0), False),
    "dock": ("dock", (3.0, 11.0), False),
    "parked_car": ("parked_car", (1.9, 4.6), True),
    "decorative_vehicle": ("decorative_vehicle", (1.9, 4.6), True),
    "planter": ("planter", (2.8, 2.8), False),
    "garden": ("garden", (8.0, 2.4), False),
    "field": ("field", (90.0, 70.0), False),
    "island": ("island", (23.0, 23.0), True),
    "drag_prep": ("drag_prep", (8.5, 22.0), False),
    "drag_tree": ("drag_tree", (3.0, 10.0), False),
    "drag_lane_mark": ("drag_lane_mark", (.35, 12.0), False),
    "drag_scoreboard": ("drag_scoreboard", (4.0, 10.0), False),
    "grandstand": ("grandstand", (36.0, 17.0), True),
    "start_line": ("start_line", (14.0, 1.2), False),
    "finish_line": ("finish_line", (14.0, 1.2), False),
    "forecourt": ("forecourt", (23.0, 16.0), False),
}


def _authoring_props(doc, width=BASE_WIDTH, height=BASE_HEIGHT):
    """Convert a bounded list of editor scenery to stable runtime props."""
    import zlib

    items = doc.get("props", [])
    limit = 8000 if doc.get("customMap") is True else 4000
    if not isinstance(items, list) or len(items) > limit:
        raise ValueError(f"At most {limit} editor-authored props may be baked")
    ids = set()
    result = []
    for raw in items:
        if not isinstance(raw, dict):
            raise ValueError("Invalid authoring prop")
        item_id = raw.get("id")
        if not isinstance(item_id, str) or not re.fullmatch(r"prop-[a-zA-Z0-9_-]{1,50}", item_id):
            raise ValueError("Invalid stable editor prop ID")
        if item_id in ids:
            raise ValueError("Duplicate editor prop ID")
        ids.add(item_id)
        type_name = raw.get("type")
        if type_name not in EDITOR_PROP_STYLES:
            raise ValueError("Unsupported production scenery type: " + str(type_name))
        x, y, scale, rotation = (raw.get("x"), raw.get("y"),
                                 raw.get("scale"), raw.get("rotation"))
        if any(type(value) not in (int, float) or not math.isfinite(value)
               for value in (x, y, scale, rotation)):
            raise ValueError("Non-finite editor scenery properties")
        if not -SCENERY_OVERHANG_M <= x <= width + SCENERY_OVERHANG_M or not -SCENERY_OVERHANG_M <= y <= height + SCENERY_OVERHANG_M:
            raise ValueError("Scenery exceeds the supported 350 m map overhang")
        if not .2 <= scale <= 5 or not -360 <= rotation <= 360:
            raise ValueError("Editor prop scale or rotation out of range")
        game_art = raw.get("assetId", "")
        available = {
            "oak": {"tree", "pine", "palm"},
            "pine": {"tree", "pine", "palm"},
            "palm": {"tree", "pine", "palm"},
            "house": {"house", "coastal_house"},
            "building": {"shop", "garage"},
            "warehouse": {"shop", "garage"},
            "garage": {"shop", "garage"},
            "gas_station": {"shop", "garage"},
            "rock": {"rock"},
            "boulder": {"rock"},
        }
        project_path = raw.get("assetPath") if str(game_art).startswith("project-") else None
        project_asset = None
        if project_path is not None:
            project_asset = resolve_asset(project_path, game_art, ROOT)
            if project_asset["type"] != type_name:
                raise ValueError("Invalid category for project map artwork")
            if raw.get("assetRegion"):
                raise ValueError("Sprite sheet regions are retired; select individual artwork")
            if raw.get("assetCollision", project_asset["collision"]) != project_asset["collision"] and not (type_name == "decorative_vehicle" and raw.get("assetCollision") == "none") and Path(project_path).name.lower() != "gridlines.png":
                raise ValueError("Asset collision differs from source metadata")
            asset_size=raw.get("assetSize")
            if not isinstance(asset_size,list) or len(asset_size)!=2 or any(type(v) not in (int,float) or not math.isfinite(v) or not 0<v<=100 for v in asset_size):
                raise ValueError("Invalid project building footprint")
        elif type_name == "decorative_vehicle":
            raise ValueError("Decorative vehicle requires individual vehicle artwork")
        elif game_art:
            if (not isinstance(game_art, str) or not game_art.startswith("game-")
                    or game_art[5:] not in available.get(type_name, set())):
                raise ValueError("Only compatible built-in or individual project artwork is supported for authored props")
        kind, base_size, solid = EDITOR_PROP_STYLES[type_name]
        if project_path is not None:
            base_size = asset_size
            solid = project_asset["collision"] == "solid"
        elif (raw.get('replaces') or type_name in {'sidewalk','guardrail'} or (type_name=='parking' and 'parkingOutline' in raw)) and raw.get('assetSize') is not None:
            base_size=raw['assetSize']
            if not isinstance(base_size,list) or len(base_size)!=2 or any(type(v) not in (int,float) or not math.isfinite(v) or not 0<v<=12000 for v in base_size):
                raise ValueError('Invalid original scenery footprint')
        axes=[raw.get('scaleX',1),raw.get('scaleY',1)]
        if any(type(v) not in (int,float) or not math.isfinite(v) or not .2<=v<=5 for v in axes):
            raise ValueError('Invalid scenery axis scale')
        size = [round(v * scale * axis, 3) for v,axis in zip(base_size,axes)]
        radius = math.hypot(*size) / 2.0 if solid else 0.0
        seed = zlib.crc32(item_id.encode("utf-8")) & 0x7fffffff
        entry = dict(kind=kind,p=[round(x,3),round(y,3)],
                     size=size,angle=math.radians(rotation),
                     color="9dac94" if kind in {"tree","pine","palm","bush"} else "bdb9a7",
                     radius=radius,solid=solid,seed=seed,
                     authoring_id=item_id,editor_type=type_name,
                     editor_scale=scale,editor_name=str(raw.get("name", ""))[:80])
        entry.update(editor_scale_x=axes[0],editor_scale_y=axes[1],editor_base_size=list(base_size))
        order = raw.get("drawOrder", 0)
        if type(order) not in (int, float) or not math.isfinite(order) or order != int(order) or not -5 <= order <= 10:
            raise ValueError("Draw order must be an integer from -5 to +10")
        if order and type_name in {"sidewalk", "guardrail"}:
            raise ValueError("Path assets keep their normal draw order")
        if order:
            entry["editor_draw_order"] = int(order)
        if "roadLayer" in raw:
            level=raw["roadLayer"]
            if type(level) not in (int,float) or level not in (-2,-1,0,1,2) or type_name in {"guardrail","sidewalk","parking"}:
                raise ValueError("Invalid scenery road level")
            if level:entry["road_layer"]=int(level)
        if 'collisionEnabled' in raw:
            if type(raw['collisionEnabled']) is not bool:raise ValueError('Invalid collision preference')
            entry['editor_collision_enabled']=raw['collisionEnabled']
            entry['solid']=raw['collisionEnabled']
        if 'buildingSnap' in raw:
            if type(raw['buildingSnap']) is not bool:raise ValueError('Invalid building snap preference')
            entry['editor_building_snap']=raw['buildingSnap']
        if 'roadFacing' in raw:
            if type(raw['roadFacing']) is not bool:raise ValueError('Road-facing preference must be true or false')
            entry['editor_road_facing']=raw['roadFacing']
        if 'roadFront' in raw:
            if type(raw['roadFront']) not in (int,float) or raw['roadFront'] not in (0,90,180,270):raise ValueError('Invalid building artwork front')
            entry['editor_road_front']=raw['roadFront']
        if type_name=='sidewalk':
            path=raw.get('sidewalkPoints',[]);walk_width=raw.get('sidewalkWidth',3)
            if type(walk_width) not in (int,float) or not math.isfinite(walk_width) or not .8<=walk_width<=12 or not isinstance(path,list) or not 2<=len(path)<=100:
                raise ValueError('Invalid sidewalk path or width')
            for p in path:
                if not isinstance(p,list) or len(p)!=2 or any(type(v) not in (int,float) or not math.isfinite(v) or abs(v)>12000 for v in p):raise ValueError('Invalid sidewalk point')
            if any(math.dist(a,b)<.5 for a,b in zip(path,path[1:])):raise ValueError('Sidewalk points are too close')
            entry.update(sidewalk_points=path,sidewalk_width=walk_width,sidewalk_scale=[scale*v for v in axes],radius=0)
        if "guardrailLayers" in raw:
            layers=raw["guardrailLayers"]
            if type_name!="guardrail" or not valid_guardrail_layers(layers):
                raise ValueError("Guardrail layers must be one or two adjacent ground/raised levels (0–2)")
            entry["guardrail_layers"]=[int(v) for v in layers]
        if "guardrailArtLayer" in raw:
            if type_name!="guardrail" or not valid_guardrail_art_layer(raw.get("guardrailLayers"),raw["guardrailArtLayer"]):
                raise ValueError("Invalid explicit guardrail artwork layer")
            entry["guardrail_art_layer"]=int(raw["guardrailArtLayer"])
        if type_name=='guardrail':
            path=raw.get('guardrailPoints',[])
            width_m=raw.get('guardrailWidth',0.65)
            if (type(width_m) not in (int,float) or not math.isfinite(width_m)
                    or not .35 <= width_m <= 2.5
                    or not isinstance(path,list) or not 2<=len(path)<=100):
                raise ValueError('Invalid solid guardrail width or path')
            transformed=[]
            for p in path:
                if (not isinstance(p,list) or len(p)!=2 or any(
                        type(v) not in (int,float) or not math.isfinite(v)
                        or abs(v)>12000 for v in p)):
                    raise ValueError('Invalid guardrail control point')
                dx,dy=p[0]*scale*axes[0],p[1]*scale*axes[1]
                rx=x+dx*math.cos(math.radians(rotation))-dy*math.sin(math.radians(rotation))
                ry=y+dx*math.sin(math.radians(rotation))+dy*math.cos(math.radians(rotation))
                if not -SCENERY_OVERHANG_M<=rx<=width+SCENERY_OVERHANG_M or not -SCENERY_OVERHANG_M<=ry<=height+SCENERY_OVERHANG_M:
                    raise ValueError('Guardrail exceeds the supported 350 m map overhang')
                transformed.append((rx,ry))
            minimum_span = .0499 if str(raw.get('id','')).startswith('prop-auto-rail-') else .5
            if any(math.dist(a,b)<minimum_span for a,b in zip(transformed,transformed[1:])):
                raise ValueError('Guardrail path points are too close')
            entry.update(guardrail_points=path,guardrail_width=width_m,
                         guardrail_scale=[scale*v for v in axes],
                         radius=0,solid=False)
        if "facadePath" in raw:
            facade = raw["facadePath"]
            prefixes = ()
            if type_name in {"building", "house", "warehouse", "garage", "gas_station"}:
                prefixes = ("Map Building Assets/Buildings/Breakwater/", "Map Building Assets/Buildings/Skyline/")
            elif type_name == "industrial_prop":
                prefixes = ("Map Building Assets/Industrial Cargo/Skyline/",)
            if (not project_asset or raw.get("replaces") or not isinstance(facade, str)
                    or not facade.startswith(prefixes)):
                raise ValueError("Incompatible building facade")
            replacement = resolve_asset(facade, asset_id(facade), ROOT)
            if replacement["path"] != facade or replacement["type"] != type_name:
                raise ValueError("Incompatible building facade")
            entry["facade_path"] = facade
        if project_path is not None:
            entry["asset_path"]=project_asset["path"]
            entry["asset_size"]=asset_size
            entry["asset_id"]=project_asset["id"]
            entry["asset_collision"]=project_asset["collision"]
        elif game_art:
            entry["asset_kind"] = game_art[5:]
            entry["asset_id"] = game_art
        if raw.get("replaces") is not None:
            source = raw["replaces"]
            editable_types = {
                "tree": {"oak", "pine", "palm"}, "pine": {"oak", "pine", "palm"},
                "palm": {"oak", "pine", "palm"}, "rock": {"rock", "boulder"},
                "house": {"house"}, "coastal_house": {"house"},
                "lodge": {"house"},
                "shop": {"building", "warehouse", "garage", "gas_station"},
                "building": {"building", "warehouse", "garage", "gas_station"},
                "warehouse": {"building", "warehouse", "garage", "gas_station"},
                "garage": {"building", "warehouse", "garage", "gas_station"},
                "workshop": {"building", "warehouse", "garage", "gas_station"},
                "cafe": {"building"}, "office": {"building"},
                "hotel": {"building"},
                "showroom": {"building", "warehouse", "garage", "gas_station"},
                "fuel": {"building", "warehouse", "garage", "gas_station"},
                "bush": {"bush"},
                "lamp": {"streetlight"}, "sign": {"sign"},
                "barrier": {"barrier"}, "dock": {"dock"},
                "lot": {"parking"}, "forecourt": {"forecourt"},
                "parked_car": {"parked_car"}, "planter": {"planter"},
                "garden": {"garden"}, "field": {"field"},
                "island": {"island"},
                "drag_prep": {"drag_prep"},
                "drag_tree": {"drag_tree"},
                "drag_lane_mark": {"drag_lane_mark"},
                "drag_scoreboard": {"drag_scoreboard"},
                "grandstand": {"grandstand"},
                "start_line": {"start_line"},
                "finish_line": {"finish_line"},
            }
            if not isinstance(source, dict) or type_name not in editable_types.get(source.get("kind"), set()):
                raise ValueError("Replacement is not compatible with its source game scenery")
            src_seed, src_p = source.get("seed"), source.get("p")
            if (type(src_seed) is not int or not 0 <= src_seed <= 2147483647
                    or not isinstance(src_p, list) or len(src_p) != 2
                    or any(type(v) not in (int,float) or not math.isfinite(v) for v in src_p)
                    or not 0 <= src_p[0] <= width or not 0 <= src_p[1] <= height):
                raise ValueError("Invalid original scenery identity")
            entry["source_replacement"] = {
                "kind": source["kind"], "seed": src_seed,
                "p": [round(float(v),3) for v in src_p]
            }
            appearance=raw.get('sourceAppearance')
            if appearance is not None:
                if not isinstance(appearance,dict) or appearance.get('kind')!=source['kind'] or appearance.get('seed')!=src_seed:
                    raise ValueError('Scenery snapshot differs from its original identity')
                original_p=appearance.get('p');original_size=appearance.get('size')
                if not isinstance(original_p,list) or len(original_p)!=2 or any(type(v) not in (int,float) or not math.isfinite(v) for v in original_p) or math.dist(original_p,src_p)>.025:
                    # Already-baked replacements can carry their edited location.
                    if not appearance.get('authoring_id')==item_id:raise ValueError('Invalid scenery snapshot position')
                if not isinstance(original_size,list) or len(original_size)!=2 or any(type(v) not in (int,float) or not math.isfinite(v) or not 0<v<=12000 for v in original_size):raise ValueError('Invalid scenery snapshot dimensions')
                if appearance.get('asset_path'):building_file(appearance['asset_path'],ROOT)
                entry['source_appearance']=dict(appearance)
            if raw.get("hidden") is not None and type(raw.get("hidden")) is not bool:
                raise ValueError("Invalid scenery visibility")
            entry["hidden"] = raw.get("hidden", False)
        if type_name == "parking":
            entry["editor_clip_pavement"] = True
            direction=raw.get("stallDirection","auto")
            if direction not in ("auto","horizontal","vertical"):
                raise ValueError("Invalid parking stall direction")
            entry["stall_direction"]=direction
            if "parkingOutline" in raw:
                outline=raw["parkingOutline"]
                if not isinstance(outline,list) or not 3<=len(outline)<=180 or any(not isinstance(p,list) or len(p)!=2 or any(type(v) not in (int,float) or not math.isfinite(v) or abs(v)>.501 for v in p) for p in outline):
                    raise ValueError("Invalid drawn parking outline")
                if any(not 6<=v<=300 for v in size):
                    raise ValueError("Parking dimensions must be 6–300 metres")
                entry["parking_outline"]=outline
            for field, raw_field, minimum, maximum, default in (
                ("stall_width", "stallWidth", 2.6, 5.2, 3.2),
                ("occupancy", "occupancy", 0.0, 1.0, .4),
                ("entrance_width", "entranceWidth", 6.0, 10.0, 8.0),
            ):
                value = raw.get(raw_field, default)
                if type(value) not in (int, float) or not math.isfinite(value) or not minimum <= value <= maximum:
                    raise ValueError("Invalid parking configuration: " + raw_field)
                entry[field] = round(float(value), 3)
        result.append(entry)
    return result


def set_road_draw_order(road, source):
    if source.get("markings") is False and road.get("kind") not in ("railway", "alley") and road.get("surface") not in ("DIRT","SAND","GRAVEL"):
        road["markings"] = False
    elif source.get("markings") is True:
        road.pop("markings", None)
    # Preserve an explicit ambient traffic choice with every road bake.
    if "trafficEnabled" in source:
        if type(source["trafficEnabled"]) is not bool:
            raise ValueError("Road trafficEnabled must be boolean")
        road["traffic_enabled"] = source["trafficEnabled"]
    else:
        road.pop("traffic_enabled", None)
    order = source.get("drawOrder", 0)
    if type(order) not in (int, float) or not math.isfinite(order) or int(order) != order or not -5 <= order <= 10:
        raise ValueError("Invalid road draw order")
    if order:
        road["editor_draw_order"] = int(order)
    else:
        road.pop("editor_draw_order", None)
