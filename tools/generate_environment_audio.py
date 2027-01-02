#!/usr/bin/env python3
"""Original environmental loops for Streetbound; no recordings or music.

Deterministic 24 kHz mono 16-bit PCM, no rhythmic musical material.
Periodically warmed biquads, event envelopes and overlap join preserve quiet
natural continuity. The source's loudness is independent of the runtime 0.8
environment gain. Rain is separate and unchanged.
"""
from __future__ import annotations
import argparse, array, math, random, sys, wave
from pathlib import Path
RATE=24000
SECONDS=16
N=RATE*SECONDS
TAU=math.tau
OUTPUT=Path(__file__).resolve().parents[1]/"assets/audio/environment_original"
KINDS=("city","residential","wind","industrial","surf","tunnel","room")
def rms(x):return math.sqrt(sum(v*v for v in x)/len(x))
def biquad(samples,cutoff,highpass=False,q=.707):
    omega=TAU*cutoff/RATE;co=math.cos(omega);alpha=math.sin(omega)/(2*q);a0=1+alpha
    if highpass:b0,b1,b2=(1+co)/2,-(1+co),(1+co)/2
    else:b0,b1,b2=(1-co)/2,1-co,(1-co)/2
    b0,b1,b2=b0/a0,b1/a0,b2/a0;a1,a2=-2*co/a0,(1-alpha)/a0
    z1=z2=0
    for _ in range(2):
        output=[]
        for x in samples:
            y=b0*x+z1;z1=b1*x-a1*y+z2;z2=b2*x-a2*y;output.append(y)
    return output
def band(n,seed,lo,hi):
    rng=random.Random(seed);x=[rng.uniform(-1,1) for _ in range(n)]
    y=biquad(biquad(x,lo,True),hi)
    k=1/max(rms(y),1e-7);return [v*k for v in y]
def gauss(t,centre,width):return math.exp(-((t-centre)/width)**2)
def bird(t,start,length,base):
    u=t-start
    if not 0<u<length:return 0.
    p=u/length;env=math.sin(math.pi*p)**2
    # brief naturalistic single syllable, irregular chirp (non-musical)
    phase=TAU*(base*u+length*350*(p*p-p*p*p*.55))
    return env*(math.sin(phase)*.85+math.sin(2*phase+.3)*.15)
def master(kind):
    n=N+RATE//5;seed=4608+KINDS.index(kind)*223
    low=band(n,seed,82,340);mid=band(n,seed+1,280,1750);high=band(n,seed+2,1000,6300)
    raw=[]
    for i in range(n):
        t=i/RATE
        if kind=="city":
            # distant tire noise, irregular brief vehicles approaching/receding
            # every several seconds, not periodic broadband wave crashes.
            pa=gauss(t,2.7,.6);pb=gauss(t,7.9,.93);pc=gauss(t,13.42,.49)
            v=.16*low[i]+.13*mid[i]+.045*high[i]
            v+=(.035*low[i]+.07*mid[i])*(pa+pb+pc)
            for c,w,f,k in [(2.7,.6,104,.045),(7.9,.93,78,.055),(13.42,.49,124,.038)]:
                env=gauss(t,c,w);p=TAU*(f*t-1.7*(t-c)**2)
                v+=env*k*(math.sin(p)+.22*math.sin(2*p+.4))
        elif kind=="residential":
            v=.07*low[i]+.10*mid[i]+.08*high[i]+.015*math.sin(TAU*96*t)+.007*math.sin(TAU*144*t)
            v+=(.03*mid[i])*gauss(t,10.4,1.1)
            for start,length,f in [(1.95,.09,2670),(2.15,.13,2450),(6.41,.07,3000),(12.7,.10,2420),(13.01,.09,2920)]:
                v+=.062*bird(t,start,length,f)
        elif kind=="wind":
            # Dry leaf rustle and diffuse airy woodland, no low periodic gust.
            leaf=.85+.08*math.sin(TAU*.31*t+.4)+.04*math.sin(TAU*.69*t+1.2)
            v=.025*low[i]+.11*mid[i]+.135*high[i]*leaf
            v+=.035*high[i]*(gauss(t,2.2,.24)+gauss(t,9.62,.43)+gauss(t,12.3,.25))
            for start,length,f in [(3.86,.07,3440),(4.09,.10,3100),(9.14,.13,2780),(13.49,.08,3150),(14.1,.1,2680)]:
                v+=.077*bird(t,start,length,f)
        elif kind=="industrial":
            # Belt-driven air handling, muted fan harmonics and two distant
            # mechanical clinks, without a high whistling induction layer.
            phase=TAU*67*t+.1*math.sin(TAU*.75*t)
            v=.12*low[i]+.065*mid[i]+.026*high[i]+.072*math.sin(phase)+.026*math.sin(2*phase+.2)+.012*math.sin(3*phase+.7)
            for start,f in [(3.6,420),(11.1,520)]:
                u=t-start
                if 0<u<.18:v+=.037*(math.sin(TAU*f*u)+.25*math.sin(TAU*f*2.7*u))*math.exp(-u/.045)*min(1,u/.003)
        elif kind=="surf":
            # Tiny waterfront laps/ripples, not breaking surf or wave roar.
            v=.012*low[i]+.09*mid[i]+.075*high[i]
            for centre,width in [(1.3,.15),(4.09,.22),(6.5,.13),(10.37,.26),(14.4,.18)]:
                v+=.033*mid[i]*gauss(t,centre,width)+.025*high[i]*gauss(t,centre,width*.7)
        elif kind=="tunnel":
            # Steady filtered ventilation and low fan blade noise. No crashing
            # weather or traffic wash in a covered concrete tube.
            p=TAU*83*t+.05*math.sin(TAU*.5*t)
            v=.09*low[i]+.047*mid[i]+.012*high[i]+.034*math.sin(p)+.014*math.sin(2*p+.4)
        else: # enclosed parking/meet room
            p=TAU*58*t+.035*math.sin(TAU*.5*t)
            v=.066*low[i]+.03*mid[i]+.012*high[i]+.045*math.sin(p)+.023*math.sin(2*p+.9)+.01*math.sin(3*p)
            for start in (5.12,12.91):
                u=t-start
                if 0<u<.16:v+=.028*mid[i]*math.exp(-u/.035)*min(1,u/.005)
        raw.append(v)
    fade=n-N
    for j in range(fade):
        b=j/fade;b=b*b*(3-2*b);raw[j]=raw[N+j]*(1-b)+raw[j]*b
    raw=raw[:N];mean=sum(raw)/N;raw=[v-mean for v in raw]
    target={"city":.138,"residential":.117,"wind":.122,"industrial":.130,"surf":.107,"tunnel":.103,"room":.093}[kind]
    gain=target/max(rms(raw),1e-7)
    raw=[math.tanh(v*gain*1.04) for v in raw]
    post=min(target/max(rms(raw),1e-7),.79/max(abs(v) for v in raw))
    return [round(32767*v*post) for v in raw]
def write(path,pcm):
    a=array.array("h",pcm)
    if sys.byteorder!="little":a.byteswap()
    with wave.open(str(path),"wb") as w:
        w.setparams((1,2,RATE,len(a),"NONE","not compressed"));w.writeframes(a.tobytes())
def verify(path,expected):
    with wave.open(str(path),"rb") as w:
        assert (w.getnchannels(),w.getsampwidth(),w.getframerate(),w.getnframes())==(1,2,RATE,N),path
        a=array.array("h");a.frombytes(w.readframes(N))
    if sys.byteorder!="little":a.byteswap()
    assert max(abs(x-y) for x,y in zip(a,expected))<=1,path
    v=[x/32768 for x in a];peak=max(abs(x) for x in v);wrap=abs(v[-1]-v[0])
    assert peak<.82 and .075<rms(v)<.17 and abs(sum(v)/N)<.002
    assert wrap<.18 and wrap<max(abs(x-y) for x,y in zip(v,v[1:]))
    print(f"{path.stem}: RMS {rms(v):.4f}, peak {peak:.4f}, seam {wrap:.4f}")
def main():
    p=argparse.ArgumentParser();g=p.add_mutually_exclusive_group(required=True);g.add_argument("--write",action="store_true");g.add_argument("--check",action="store_true");args=p.parse_args()
    if args.write:OUTPUT.mkdir(parents=True,exist_ok=True)
    for k in KINDS:
        pcm=master(k);path=OUTPUT/(k+".wav")
        if args.write:write(path,pcm)
        verify(path,pcm)
    print("Original environmental loops: PASS")
if __name__=="__main__":main()
