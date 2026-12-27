import numpy as np, wave, os
from seg import *
HERE=None
_c={}
def src(k):
    k=str(k); k=k.zfill(4) if k.isdigit() else k
    if k not in _c: _c[k]=np.load(f'{HERE}/npy/{k}.npy').astype(np.float64)
    return _c[k]
def filt(x,lo=0,hi=0,sr=SR,order=2):
    n=1<<int(np.ceil(np.log2(len(x)+4096))); F=np.fft.rfft(x,n); f=np.fft.rfftfreq(n,1/sr)+1e-6
    if lo: F*=1/np.sqrt(1+(lo/f)**(2*order))
    if hi: F*=1/np.sqrt(1+(f/hi)**(2*order))
    return np.fft.irfft(F,n)[:len(x)]
def level(x,sr=SR):
    """loudest 60 ms, weighted roughly as the ear hears it (dB)"""
    y=filt(np.asarray(x,float),lo=180,hi=9000,sr=sr,order=1); h=int(.02*sr); n=max(len(y)//h,1)
    e=(np.resize(y,n*h).reshape(n,h)**2).mean(1); e=np.convolve(e,np.ones(3)/3,'same') if n>3 else e
    return 10*np.log10(e.max()+1e-12)
def fade(x,a=.004,b=.03):
    x=x.copy(); a=min(int(a*SR),len(x)//4); b=min(int(b*SR),len(x)//2)
    if a: x[:a]*=np.linspace(0,1,a)
    if b: x[-b:]*=np.cos(np.linspace(0,np.pi/2,b))**2
    return x
def pitch(x,p):
    if p==1: return x
    if p>1: x=filt(x,hi=19000/p,order=4)
    n=int(len(x)/p); return np.interp(np.arange(n)*p,np.arange(len(x)),x)
def cut(x,a,b,pre=.006,tail=.12):
    a=max(0,int(a-pre*SR)); b=min(len(x),int(b+tail*SR)); return fade(x[a:b],.003,min(tail+.02,.25))
def src(k,_o=src): return _o(k)
def pick(k,i=0,n=1,maxlen=2.5,tail=.12,drop=26,gap=.09,minlen=.03):
    x=src(k); s=segs(x,drop,gap,minlen)[i:i+n]
    return [cut(x,a,min(b,a+maxlen*SR),tail=tail) for a,b in s]
def best(k,n,lo=.08,hi=.8,tail=.1,drop=26,gap=.09):
    """the n stretches of a normal length and loudness, spread over the take"""
    x=src(k); s=[(a,b) for a,b in segs(x,drop,gap) if lo<=(b-a)/SR<=hi]
    if not s: return []
    lv=np.array([level(x[a:b]) for a,b in s]); m=np.median(lv); o=np.argsort(np.abs(lv-m-1))[:n*2]
    o=sorted(o)[::max(1,len(o)//n)][:n]
    return [cut(x,*s[i],tail=tail) for i in o]
def whole(k,a=0,b=None,tail=.15):
    x=src(k); x=x[int(a*SR):int(b*SR) if b else len(x)]
    s=segs(x,45,.5); 
    if s: x=x[max(0,s[0][0]-300):min(len(x),s[-1][1]+int(.2*SR))]
    return [fade(x,.003,tail)]
def P(l,*ps): return [pitch(x,p) for x in l for p in ps]
def F(l,lo=0,hi=0): return [filt(x,lo,hi) for x in l]
def mix(a,b,g=0,at=0):
    out=[]
    for i,x in enumerate(a):
        y=b[i%len(b)]; x=x*10**(-level(x)/20); y=y*10**((g-level(y))/20); d=int(at*SR)
        z=np.zeros(max(len(x),len(y)+d)); z[:len(x)]+=x; z[d:d+len(y)]+=y; out.append(z)
    return out
def seqn(l,gaps):
    out=[]; 
    for i,x in enumerate(l): out+= [x*10**(-level(x)/20), np.zeros(int(gaps[i%len(gaps)]*SR))]
    return np.concatenate(out)
def limit(x,c=.92):
    a=np.abs(x); return np.where(a<c*.7,x,np.sign(x)*(c*.7+c*.3*np.tanh((a-c*.7)/(c*.3))))
def shot(x,lv,lo=45):
    x=filt(x,lo=lo); h=220; e=env(x,h); i=int(np.argmax(e>e.max()*.13)); x=x[max(0,i*h-250):]; x=x*10**((lv-level(x))/20); return fade(limit(x),.002,.02)
def loop(k,a,l,lv,x=3.0,lo=0,hi=0,even=.0):
    s=src(k) if not isinstance(k,np.ndarray) else k
    n=int(l*SR); c=int(x*SR); a=int(a*SR); a=max(0,min(a,len(s)-n-c)); n=min(n,len(s)-c)
    y=filt(s[a:a+n+c],lo,hi)
    if even:   # ride out the swells
        h=SR; c2=np.cumsum(np.pad(y**2,(h,h))); e=np.sqrt((c2[2*h:]-c2[:-2*h])/(2*h)+1e-12)[:len(y)]; y=y*(np.median(e)/e)**even
    w=np.linspace(0,np.pi/2,c); z=y[:n].copy(); z[:c]=y[:c]*np.sin(w)+y[n:n+c]*np.cos(w)
    r=20*np.log10(np.sqrt((filt(z,180,9000,order=1)**2).mean())+1e-12); return limit(z*10**((lv-r)/20))
def save(p,x):
    d=(np.clip(x,-1,1)*32767).astype('<i2')
    with wave.open(p,'wb') as w: w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes(d.tobytes())
