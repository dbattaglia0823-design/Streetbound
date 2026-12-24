#!/usr/bin/env python3
"""Run private, isolated real ENet ambient AFK traffic regression.
Default: independent baked fixture. --fixture can verify a supplied
immutable fixture archive; no publication selector is changed.
No production map selection or saved career is modified by this script.
"""
import argparse
import hashlib
import re
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'tools'))
from gameplay_qa import profile_env,isolation_command

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--godot',required=True)
    parser.add_argument('--fixture',type=Path)
    args=parser.parse_args()
    engine=str(Path(args.godot).resolve(strict=True))
    runtime=ROOT/'.runtime'
    runtime.mkdir(exist_ok=True)
    folder=Path(tempfile.mkdtemp(prefix='traffic-afk-enet-',dir=runtime))
    source=ROOT/'tests/fixtures/traffic-afk-bypass.world.json'
    fixture=args.fixture.resolve(strict=True) if args.fixture else folder/'traffic.stream.json'
    if not args.fixture:
        subprocess.run([sys.executable,'-B',str(ROOT/'tools/build_custom_test_world.py'),'--source',str(source),'--output',str(fixture)],cwd=ROOT,check=True,timeout=60)
    fixture_sha=sha(fixture)
    manifest=ROOT/'worlds/active-world.json'
    before=sha(manifest)
    print('Evidence:',folder,'fixture SHA:',fixture_sha,flush=True)
    invite=folder/'invite.txt'
    with socket.socket(socket.AF_INET,socket.SOCK_DGRAM) as sock:
        sock.bind(('127.0.0.1',0))
        port=str(sock.getsockname()[1])
    processes=[]
    try:
        for role in ('host','guest'):
            home=folder/(role+'-home');home.mkdir()
            env=profile_env(home)
            pre=subprocess.run(isolation_command(engine,folder),cwd=ROOT,env=env,capture_output=True,text=True,timeout=30)
            if pre.returncode or 'QA PROFILE: PASS' not in pre.stdout:
                raise RuntimeError(role+' profile isolation failed: '+pre.stdout+pre.stderr)
            log=(folder/(role+'.log')).open('w')
            process=subprocess.Popen([engine,'--headless','--audio-driver','Dummy','--path',str(ROOT),'--script','res://tests/traffic_afk_online_probe.gd','--',role,port,str(invite),str(fixture)],env=env,cwd=ROOT,stdout=log,stderr=subprocess.STDOUT)
            processes.append((role,process,log))
            if role=='host':
                deadline=time.monotonic()+30
                while process.poll() is None and not invite.exists() and time.monotonic()<deadline:time.sleep(.05)
                if not invite.exists():raise RuntimeError('host did not create invite')
        deadline=time.monotonic()+150
        for role,process,log in processes:process.wait(timeout=max(1,deadline-time.monotonic()))
    finally:
        for role,process,log in processes:
            if process.poll() is None:process.kill();process.wait()
            log.close()
        if sha(manifest)!=before or sha(fixture)!=fixture_sha:
            raise RuntimeError('immutable manifest or fixture changed')
    for role,process,log in processes:
        output=(folder/(role+'.log')).read_text()
        print(output,flush=True)
        if process.returncode or f'AMBIENT AFK ONLINE {role.upper()}: PASS' not in output or fixture_sha not in output or re.search(r'SCRIPT ERROR:|ERROR: Failed to load script|Parse Error:|^FAIL ',output,re.M):
            raise RuntimeError(role+' real ENet ambient AFK regression failed')
    print('AMBIENT AFK ENET: PASS; immutable manifest/fixture preserved')

if __name__=='__main__':
    main()
