"""Shelf-safe Blender command. Produces editable scenes, never changes live assets."""
import argparse,os,shutil,subprocess,tempfile
from pathlib import Path

here=Path(__file__).resolve().parent
parser=argparse.ArgumentParser()
parser.add_argument('groups',nargs='*',help='parts, canopy, coast, yard, haul, hedges, planting, fleet or coach')
parser.add_argument('--parts',nargs='+',help='Build individual Workshop slots')
parser.add_argument('--out',type=Path,help='Parent of a new, unique scene directory')
parser.add_argument('--blender',default=os.getenv('BLENDER') or shutil.which('blender') or '/Applications/Blender.app/Contents/MacOS/Blender')
args=parser.parse_args()
groups=['parts','canopy','coast','yard','haul','hedges','planting','fleet']
requested=args.groups or (['parts'] if args.parts else groups)
if not set(requested)<=set(groups+["coach"]) or (args.parts and 'parts' not in requested):parser.error('Invalid model group')
folder=args.out or Path(tempfile.gettempdir())
folder.mkdir(parents=True,exist_ok=True)
if not subprocess.check_output([args.blender,'--version'],text=True).startswith('Blender 4.'):
    parser.error('Use Blender 4.x for these sources')
out=Path(tempfile.mkdtemp(prefix='Skyline-',dir=folder)).resolve()
print('Editable scenes',out,flush=True)
for group in dict.fromkeys(requested):
    target=out/group
    subprocess.run([args.blender,'-b','--factory-startup','--disable-autoexec','-noaudio','-t','4',
        '--python-exit-code','1','--python',str(here/(group+'.py')),'--',str(target),
        *(args.parts or [] if group=='parts' else [])],check=True)
    if not list(target.glob('*.blend')):raise RuntimeError('Expected editable scenes')
print('Finished',out)
