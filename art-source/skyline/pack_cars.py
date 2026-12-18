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
        if min(*box[:2],im.width-box[2],im.height-box[3])<2:
            raise ValueError(file)
        im=im.crop((box[0]-2,box[1]-2,box[2]+2,box[3]+2))
        im.save(file.with_suffix('.webp'),quality=96,method=6)
        emit(file.stem,file.with_suffix('.webp'))
