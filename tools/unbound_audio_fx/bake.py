"""Reproducible, wholly original contact and environmental Foley; no recordings or music.
Build-time only (numpy/scipy). The installed bank is Godot PCM with explicit seamless loops.
"""
import base64, json, wave, sys
from pathlib import Path
import numpy as np
from scipy import signal
from scipy.ndimage import gaussian_filter1d
R=32000
out=Path(__file__).parent/'bank';out.mkdir(exist_ok=True)
qa=Path(__file__).resolve().parents[2]/'build/unbound_audio_fx/qa';qa.mkdir(parents=True,exist_ok=True)
rng=np.random.default_rng(411009)
stats={}; waves={}
def band(x,lo,hi):
    return signal.sosfilt(signal.butter(2,[lo,hi],fs=R,btype='bandpass',output='sos'),x)
def noise(n,lo,hi):
    x=band(rng.standard_normal(n),lo,hi);return x/(np.std(x)+1e-8)
def save(name,x,l=False,ceiling=.52):
    x=np.asarray(x);x=x-x.mean(axis=0);x=x/(np.max(np.abs(x))+1e-9)*ceiling
    if not l:
        n=int(R*.004);x[:n]*=np.linspace(0,1,n);x[-n:]*=np.linspace(1,0,n)
    pcm=np.rint(x*32767).astype('<i2')
    enc=base64.b64encode(pcm.tobytes()).decode()
    (out/(name+'.tres')).write_text('[gd_resource type="AudioStreamWAV" format=3]\n\n[resource]\nformat = 1\nmix_rate = %d\nstereo = %s\nloop_mode = %d\nloop_begin = 0\nloop_end = %d\ndata = PackedByteArray("%s")\n'%(R,str(x.ndim==2).lower(),int(l),len(x),enc),encoding='ascii')
    stats[name]=dict(seconds=round(len(x)/R,3),peak_dBFS=round(20*np.log10(abs(x).max()+1e-9),2),rms_dBFS=round(10*np.log10(np.mean(x*x)+1e-9),2),boundary_delta=float(np.max(abs(x[-1]-x[0]))),p99_adjacent=float(np.percentile(abs(np.diff(x,axis=0)),99)))
    waves[name]=x
def pulse(t,offset,attack,decay):
    u=np.maximum(0,t-offset);return (1-np.exp(-u/attack))*np.exp(-u/decay)
# Separate heel, sole roll and toe-off; loose grains/vegetation/water get their own texture.
for m,pars in dict(hard=(84,260,1650,.018,.11),gravel=(68,800,5500,.023,.20),grass=(63,380,3800,.028,.17),wood=(115,240,2400,.031,.13),wet=(67,650,5000,.017,.19),soil=(64,200,1800,.035,.15)).items():
    for k in range(4):
        t=np.arange(int(R*.49))/R;f,lo,hi,dec,roll=pars
        f*=rng.uniform(.91,1.08);off=rng.uniform(.058,.093)
        heel=np.sin(2*np.pi*(f*t+(.24 if m=='wood' else .48)*(1-np.exp(-t/.016))))*pulse(t,0,.002,dec)
        x=heel+.30*noise(len(t),80,410)*pulse(t,0,.003,dec*1.1)
        x+=noise(len(t),lo,hi)*(.26*pulse(t,.004,.002,dec)+roll*pulse(t,off,.006,.034))
        if m=='wood': x+=.30*np.sin(2*np.pi*435*t)*pulse(t,.002,.001,.031)+.18*np.sin(2*np.pi*256*t)*pulse(t,off,.002,.033)
        count={'gravel':26,'grass':14,'hard':3,'wood':3,'wet':22,'soil':7}[m]
        for j in range(count):
            u=rng.uniform(.008,.20); e=pulse(t,u,.0007,rng.uniform(.0018,.009))
            w=rng.uniform(lo,hi); c=np.sin(2*np.pi*(w*(t-u)+(.28*np.sin((t-u)*90) if m=='wet' else 0)))
            x+=rng.uniform(.06,.26)*e*(c if m=='wet' else noise(len(t),max(90,w*.55),min(14000,w*1.6)))
        save(m+str(k),x)
for name in ['scuff','land','knock','confirm','focus']:
    for k in range(2):
        t=np.arange(int(R*.38))/R; r=rng.uniform(.92,1.08)
        if name in ['confirm','focus']:
            # Short physical switch, not musical notes.
            x=noise(len(t),550,5200)*pulse(t,0,.0007,.007)+.42*np.sin(2*np.pi*(680 if name=='focus' else 410)*r*t)*pulse(t,0,.001,.009)
            if name=='confirm': x+=.52*noise(len(t),350,1700)*pulse(t,.026,.001,.008)
        elif name=='scuff': x=noise(len(t),180,2400)*pulse(t,.005,.014,.049)+.35*noise(len(t),50,125)*pulse(t,0,.006,.052)
        else:
            x=(np.sin(2*np.pi*(55 if name=='land' else 115)*r*t)+.64*noise(len(t),70,890))*pulse(t,.002,.004,.047)+.47*noise(len(t),170,2400)*pulse(t,.035,.003,.035)
        save(name+str(k),x,ceiling=.46)
def bed(name,secs,stereo=False):
    n=int(R*(secs+1));t=np.arange(n)/R
    def layer():
        if name=='wind': a,b,c,d=42,430,330,1620
        elif name=='leaves': a,b,c,d=330,2200,2100,7000
        else:a,b,c,d=95,1150,600,4800
        mod=gaussian_filter1d(rng.standard_normal(int(secs*9)+24),1.25)
        env=np.interp(t,np.linspace(0,t[-1],len(mod)),mod)
        slow=.63+.28*np.tanh(env*1.6)
        x=slow*(.77*noise(n,a,b)+.28*noise(n,c,d))
        if name=='leaves':
            for j in range(int(secs*5)):
                k=rng.integers(0,n-4800);u=np.arange(4800)/R;x[k:k+len(u)]+=.5*noise(len(u),1100,6400)*pulse(u,0,.012,.026)
        if name=='water':
            for j in range(int(secs*11)):
                k=rng.integers(0,n-3300);u=np.arange(3300)/R;x[k:k+len(u)]+=.21*np.sin(2*np.pi*(rng.uniform(500,1450)*u+4*u*u))*pulse(u,0,.003,.024)
        return x
    x=layer()
    if stereo: x=np.stack([x*.78+layer()*.48,x*.78+layer()*.48],axis=1)
    # First second crossfades untrimmed continuation into start. At wrap, neighbors were adjacent samples.
    f=np.sin(np.linspace(0,np.pi/2,R))**2
    if stereo:f=f[:,None]
    x[:R]=x[-R:]*(1-f)+x[:R]*f;x=x[:-R]
    save(name,x,True,.45)
bed('wind',12.23,True);bed('leaves',8.73);bed('water',9.83)
# Representative mock mix with the same conservative event gains. Not labelled in-game capture.
n=R*12; mix=waves['wind'][:n]*.12
for i,m in enumerate(['hard','hard','hard','gravel','gravel','gravel','grass','grass','wood','wood','wet','wet','soil','soil','hard','hard']):
    o=int((.5+i*.63)*R);x=waves[m+str(i%4)]*.43
    pan=(-1)**i*.14;mix[o:o+len(x)]+=x[:,None]*np.array([.7-pan,.7+pan])
o=int(10.98*R);x=waves['land0']*.48;mix[o:o+len(x)]+=x[:,None]
with wave.open(str(qa/'UNBOUND-Foley-preview.wav'),'wb') as f:
    f.setparams((2,2,R,0,'NONE',''));f.writeframes(np.rint(mix*32767).astype('<i2').tobytes())
(qa/'bank-levels.json').write_text(json.dumps(stats,indent=2))
assert max(v['peak_dBFS'] for v in stats.values()) < -5.0
assert all(stats[n]['boundary_delta']<stats[n]['p99_adjacent'] for n in ('wind','water','leaves'))
print(len(stats),'PCM resources; preview peak',round(20*np.log10(abs(mix).max()),2))
