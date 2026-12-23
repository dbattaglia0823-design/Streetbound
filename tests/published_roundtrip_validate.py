"""Compare two production bakes of exact selected authored data, one after JS normalization."""
import json,sys
from pathlib import Path
from published_map_fixture import active_source,bake
def main(source_file):
    base=bake(active_source());reopened=bake(json.loads(Path(source_file).read_text()))
    for key in ('roads','nodes','terrain','pois','spawn','props','editor_races','editor_markers','junctions','road_connections'):
        assert base[key]==reopened[key],f'Browser roundtrip changed {key}'
    print('PUBLISHED MAP ROUNDTRIP: PASS')
if __name__=='__main__':
    if len(sys.argv)!=2:raise SystemExit('Usage: published_roundtrip_validate.py <editor snapshot.json>')
    main(sys.argv[1])
