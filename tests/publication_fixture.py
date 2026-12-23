"""Disposable release roots seeded from the exact checked-in fallback package.
All actual map source, archive and pointers remain strictly read-only.
"""
import copy,json,shutil,sys
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'))
from publish_custom_world import DEFAULT,active_manifest,validated_manifest

def copy_file(path,target):
    target.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(path,target)

def seeded_project(root,*,active=True,art=False,current=False):
    root=Path(root);(root/'worlds').mkdir(parents=True,exist_ok=True)
    catalog=json.loads((ROOT/'worlds/map-catalog.json').read_bytes())
    copy_file(ROOT/'worlds/map-catalog.json',root/'worlds/map-catalog.json')
    descriptors=[ROOT/entry.removeprefix('res://') for entry in catalog['maps']]
    manifests=[]
    for descriptor in descriptors:
        copy_file(descriptor,root/descriptor.relative_to(ROOT))
        manifests.append(json.loads(descriptor.read_bytes()))
    if DEFAULT not in manifests:manifests.append(copy.deepcopy(DEFAULT))
    if current:
        chosen,_,_=active_manifest(ROOT)
        if chosen not in manifests:manifests.append(chosen)
    for manifest in manifests:
        _,archive,source=validated_manifest(manifest,ROOT)
        for resource,path in ((manifest['archive'],archive),(manifest['source'],source)):
            copy_file(path,root/resource.removeprefix('res://'))
        if art:
            data=json.loads(archive.read_bytes())
            for entry in data.get('editor_asset_manifest',[]):
                relative=Path(entry['path']);assert relative.parts[0]=='assets' and '..' not in relative.parts
                target=root/relative
                if not target.exists():copy_file(ROOT/relative,target)
    if active:(root/'worlds/active-world.json').write_bytes((ROOT/'worlds'/('active-world.json' if current else 'testing-map.json')).read_bytes())
    return root

def selected(root):
    manifest,archive,source=active_manifest(root)
    return manifest,archive,source,json.loads(source.read_bytes())

def snapshot(root):
    return {p.relative_to(root).as_posix():p.read_bytes() for p in (root/'worlds').rglob('*.json')}
