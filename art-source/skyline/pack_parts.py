"""Stage transparent part artwork. Do not modify tracked art in this command."""
import sys
from pathlib import Path
from PIL import Image
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'environment'))
from package import emit

folder=Path(sys.argv[1])
for file in sorted(folder.glob('*.png')):
    with Image.open(file) as im:
        alpha=im.getchannel("A")
        box=alpha.getbbox()
        if alpha.getextrema()!=(0,255) or min(*box[:2],im.width-box[2],im.height-box[3])<2:
            raise ValueError(file)
        if not file.stem.endswith('-model'):
            if not file.with_suffix('.blend').exists():
                raise ValueError('Missing editable scene')
            im.thumbnail((256,256),Image.Resampling.LANCZOS)
        im.save(file.with_suffix('.webp'),quality=95,method=6)
        emit(file.stem,file.with_suffix('.webp'))
