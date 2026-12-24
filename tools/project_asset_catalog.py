"""Validated, recursive project map-art catalog shared by both editors and world baker.

Legacy assets/Buildings paths remain valid. New artwork lives under
assets/Map Building Assets/<category>/ and may use sidecar *.asset.json metadata.
Individual assets/Vehicles artwork is exposed as solid decorative scenery.
Sprite sheets are not supported. Paths are never accepted outside these roots.
"""
import hashlib
import json
import re
import struct
import xml.etree.ElementTree as ET
from pathlib import Path
from urllib.parse import quote

ROOT = Path(__file__).resolve().parents[1]
EXTENSIONS = {'.png', '.webp', '.svg'}
LEGACY = 'Buildings'
LIBRARY = 'Map Building Assets'
VEHICLES = 'Vehicles'
LEGACY_MAP_ART = {f"Map Building Assets/Nature/{kind}.svg" for kind in ("Oak", "Pine", "Palm", "Rock")}
ALLOWED_KINDS = {'house', 'building', 'warehouse', 'garage', 'gas_station',
                 'industrial_prop', 'road_prop', 'ground_decal',
                 'oak', 'pine', 'palm', 'bush', 'rock', 'boulder', 'decorative_vehicle'}


def asset_id(path):
    return 'project-' + hashlib.sha256(path.encode('utf-8')).hexdigest()[:24]


def building_file(relative, root=ROOT):
    """Backward-compatible name used by the authoritative world importer."""
    if not isinstance(relative, str) or '\\' in relative or ':' in relative:
        raise ValueError('Invalid project artwork path')
    parts = relative.split('/')
    if len(parts) < 2 or parts[0] not in {LEGACY, LIBRARY, VEHICLES} or any(
            p in ('', '..', '.') for p in parts):
        raise ValueError('Project artwork must be inside an approved asset folder')
    target = (root / 'assets' / relative).resolve()
    allowed_root = (root / 'assets' / parts[0]).resolve()
    if not target.is_relative_to(allowed_root) or target.suffix.lower() not in EXTENSIONS:
        raise ValueError('Unsupported project artwork: ' + relative)
    if any(p.casefold() == 'sprite sheets' for p in parts) or target.with_suffix('.sheet.json').is_file():
        raise ValueError('Sprite sheet artwork is retired: ' + relative)
    if not target.is_file():
        matches = []
        assets = (root / 'assets').resolve()
        for base in ((VEHICLES,) if parts[0] == VEHICLES else (LEGACY, LIBRARY)):
            folder = assets / base
            if not folder.is_dir():
                continue
            for candidate in folder.rglob('*'):
                if candidate.name != parts[-1] or not candidate.is_file() or candidate.is_symlink():
                    continue
                actual = candidate.resolve()
                if not actual.is_relative_to(folder.resolve()) or not actual.is_relative_to(assets):
                    continue
                if any(p.casefold() == 'sprite sheets' or p.startswith('.') for p in candidate.relative_to(assets).parts):
                    continue
                if candidate.with_suffix('.sheet.json').is_file():
                    continue
                if actual not in matches:
                    matches.append(actual)
        if len(matches) != 1:
            detail = 'no exact filename match' if not matches else 'multiple exact filename matches: ' + ', '.join(str(p.relative_to(assets)) for p in sorted(matches))
            raise ValueError('Missing project artwork: ' + relative + ' (' + detail + ')')
        target = matches[0]
    return target


def dimensions(path):
    with path.open('rb') as stream:
        data = stream.read(64)
    if data[:8] == b'\x89PNG\r\n\x1a\n':
        return struct.unpack('>II', data[16:24])
    if data[:4] == b'RIFF' and data[8:12] == b'WEBP':
        if data[12:16] == b'VP8X':
            return (1 + int.from_bytes(data[24:27], 'little'),
                    1 + int.from_bytes(data[27:30], 'little'))
        if data[12:16] == b'VP8L':
            bits = int.from_bytes(data[21:25], 'little')
            return ((bits & 16383) + 1, ((bits >> 14) & 16383) + 1)
        if data[12:16] == b'VP8 ' and data[23:26] == b'\x9d\x01\x2a':
            return (int.from_bytes(data[26:28], 'little') & 16383,
                    int.from_bytes(data[28:30], 'little') & 16383)
    if path.suffix.lower() == '.svg':
        element = ET.parse(path).getroot()
        box = element.get('viewBox', '').replace(',', ' ').split()
        if len(box) == 4:
            return float(box[2]), float(box[3])
        return (float(element.get('width', '0').removesuffix('px')),
                float(element.get('height', '0').removesuffix('px')))
    raise ValueError('Unreadable asset image')


def _read_meta(path):
    if not path.is_file():
        return {}
    if path.stat().st_size > 100_000:
        raise ValueError('Asset metadata exceeds 100 KB')
    data = json.loads(path.read_text(encoding='utf-8'))
    if not isinstance(data, dict):
        raise ValueError('Asset metadata must be a JSON object')
    return data


def _default_type(relative):
    if relative.startswith(VEHICLES + '/'):
        return 'decorative_vehicle'
    folders = relative.lower().replace('\\', '/')
    filename = Path(relative).stem.lower()
    if 'ground decal' in folders or 'decal' in folders:
        return 'ground_decal'
    if any(word in folders for word in ('road', 'infrastructure', 'traffic', 'barrier')):
        return 'road_prop'
    if any(word in folders for word in ('industrial', 'construction', 'pallet',
                                        'dumpster', 'cargo', 'container')):
        return 'industrial_prop'
    if 'house' in filename and 'warehouse' not in filename:
        return 'house'
    if 'warehouse' in filename:
        return 'warehouse'
    if 'garage' in filename:
        return 'garage'
    if 'gas station' in filename:
        return 'gas_station'
    if relative.startswith(LEGACY + '/') or 'building' in folders:
        return 'building'
    return 'industrial_prop'


def _size(meta):
    raw = meta.get('worldSize')
    if raw is None:
        return None
    if (not isinstance(raw, list) or len(raw) != 2 or
            any(type(v) not in (int, float) or not 0 < v <= 100 for v in raw)):
        raise ValueError('worldSize must contain two positive metre dimensions')
    return [float(v) for v in raw]


def _entry(relative, width, height, mtime, meta, label=None, region=None):
    vehicle = relative.startswith(VEHICLES + '/')
    kind = 'decorative_vehicle' if vehicle else meta.get('type', _default_type(relative))
    if kind == 'decorative_vehicle' and not vehicle:
        raise ValueError('Vehicle art must be in Vehicles')
    if kind not in ALLOWED_KINDS:
        raise ValueError('Unsupported asset type')
    collision = 'solid' if vehicle else meta.get('collision', 'none' if kind == 'ground_decal' else 'solid')
    if Path(relative).name.lower() == 'gridlines.png':
        collision = 'none'
    if collision not in ('solid', 'none'):
        raise ValueError('Asset collision must be solid or none')
    name = label or meta.get('name') or Path(relative).stem
    if not isinstance(name, str) or not name.strip() or len(name) > 100:
        raise ValueError('Invalid asset name')
    source_name = name
    name = re.sub(r'(?<=[a-z])(?=[A-Z])', ' ', name).replace('_', ' ').replace('-', ' ')
    source_id = relative + ('#' + source_name if region else '')
    result = dict(id=asset_id(source_id), path=relative, name=name, type=kind,
                  category=('Police vehicles' if relative.startswith('Vehicles/Police/') else 'Traffic vehicles' if relative.startswith('Vehicles/Traffic Vehicles/') else 'Player vehicles') if vehicle else (relative.split('/')[1] if relative.startswith(LIBRARY + '/') else 'Buildings'),
                  width=width, height=height, collision=collision,
                  src='/game-assets/' + quote(relative, safe='/') + '?v=' + str(mtime))
    size = _size(meta)
    if size:
        result['worldSize'] = size
    if region:
        result['region'] = region
    return result


def _original_art_routes(root):
    file = root / "data/original_art_routes.json"
    if not file.is_file():
        return {}
    raw = json.loads(file.read_text(encoding="utf8"))
    if raw.get("format") != "streetbound.original-art-routing":
        return {}
    return raw.get("substitutions", {})


def catalog(root=ROOT, *, reviewed_preview=False):
    # Keep paused assets resolvable for existing maps, but make them
    # non-placeable in production editors. Reviewed versions are opt-in.
    result = []
    original_routes = _original_art_routes(root)
    preview_file = root / 'art-source/skyline/previews.json'
    previews = json.loads(preview_file.read_text(encoding='utf8')) if reviewed_preview and preview_file.is_file() else {}
    for base in (LEGACY, LIBRARY, VEHICLES):
        folder = root / 'assets' / base
        if not folder.exists():
            continue
        for path in sorted(folder.rglob('*'), key=lambda p: p.as_posix().casefold()):
            if path.suffix.lower() not in EXTENSIONS or not path.is_file():
                continue
            relative = path.relative_to(root / 'assets').as_posix()
            try:
                building_file(relative, root)
                width, height = dimensions(path)
                if not (0 < width <= 16384 and 0 < height <= 16384):
                    continue
                meta = _read_meta(path.with_suffix('.asset.json'))
                item = _entry(relative, width, height, path.stat().st_mtime_ns, meta)
                if relative in LEGACY_MAP_ART:
                    item["legacyArt"] = True
                paused = ("/Skyline/" in relative or "/Breakwater/" in relative
                          or relative.endswith("/Crown and Chip Casino.webp"))
                if paused and not reviewed_preview:
                    item['pausedArt'] = True
                    route = original_routes.get(relative, {})
                    if route:
                        try:
                            original = building_file(route['path'], root)
                            item['displayPath'] = route['path']
                            item['displayQuarterTurns'] = int(route.get('quarter_turns', 0))
                            item['displayVersion'] = str(original.stat().st_mtime_ns)
                        except (OSError, ValueError, KeyError):
                            pass
                key = previews.get(relative, '')
                if re.fullmatch(r'[a-z0-9-]+', key):
                    art = root / 'assets/Skyline' / (key + '.webp')
                    if art.is_file():
                        item['preview'] = key
                        item['previewVersion'] = str(art.stat().st_mtime_ns)
                result.append(item)
            except (ValueError, OSError, ET.ParseError, struct.error,
                    json.JSONDecodeError):
                continue
    return result


def resolve_asset(relative, identifier, root=ROOT):
    """Validate a saved ID against actual individual artwork."""
    actual = building_file(relative, root)
    canonical = actual.relative_to((root / 'assets').resolve()).as_posix()
    if identifier in {asset_id(relative), asset_id(canonical)}:
        width, height = dimensions(actual)
        if not (0 < width <= 16384 and 0 < height <= 16384):
            raise ValueError('Invalid project artwork dimensions: ' + canonical)
        return _entry(canonical, width, height, actual.stat().st_mtime_ns,
                      _read_meta(actual.with_suffix('.asset.json')))
    raise ValueError('Unknown or moved project asset: ' + relative)
