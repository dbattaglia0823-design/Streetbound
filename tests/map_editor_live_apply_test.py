"""Real generic publication: edit an authored tree, preserve collision and art,
hide/remove it without duplication, keep every earlier immutable package."""
import hashlib,json,tempfile
from pathlib import Path
from unittest.mock import patch
from publication_fixture import ROOT,seeded_project,selected,snapshot
import map_editor_server as server

def main():
    before={p:hashlib.sha256(p.read_bytes()).hexdigest() for p in [ROOT/'worlds/active-world.json',*(ROOT/'worlds/published').glob('*.world.json')]}
    with tempfile.TemporaryDirectory(prefix='streetbound-live-publish-') as temp:
        root=seeded_project(Path(temp),art=True)
        manifest,baked,source,doc=selected(root);original=snapshot(root)
        raw=json.loads(baked.read_bytes())
        prop=next(p for p in doc['props'] if p['type'] in ('oak','pine') and p.get('assetId','').startswith('game-'))
        item=next(p for p in raw['props'] if p.get('authoring_id')==prop['id'])
        source_id=prop['id']
        prop.update(assetId='game-pine',collisionEnabled=True,assetSize=item['editor_base_size'],
                    replaces=dict(kind=item['kind'],seed=item['seed'],p=item['p']),sourceAppearance=item,hidden=False)
        with patch.object(server,'ROOT',root):
            output=server.transactional_rebuild(doc,server.digest(baked));assert output['ok']
            updated_manifest,updated_baked,updated_source,reopened=selected(root)
            changed=json.loads(updated_baked.read_bytes())
            adopted=[p for p in changed['props'] if p.get('authoring_id')==source_id]
            assert len(adopted)==1 and adopted[0]['asset_kind']=='pine'
            assert adopted[0]['solid'] and adopted[0]['source_replacement']['seed']==item['seed']
            assert updated_manifest['id']==manifest['id']
            assert all((root/path).read_bytes()==data for path,data in original.items() if path!='worlds/active-world.json')
            prop['hidden']=True
            output=server.transactional_rebuild(doc,server.digest(updated_baked));assert output['ok']
            _,hidden_baked,_,_=selected(root)
            hidden=json.loads(hidden_baked.read_bytes())
            assert not any(p.get('authoring_id')==source_id for p in hidden['props'])
            assert not any(p.get('kind')==item['kind'] and p.get('seed')==item['seed'] and p.get('p')==item['p'] for p in hidden['props'])
            assert json.loads(updated_source.read_bytes())==reopened
    assert all(hashlib.sha256(p.read_bytes()).hexdigest()==digest for p,digest in before.items())
    print('LIVE MAP APPLY: authored artwork, collision, hidden original, immutable publications: PASS')
if __name__=='__main__':main()
