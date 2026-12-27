import aud,sys,os,glob,numpy as np
here=sys.argv[-1]
for f in sorted(glob.glob(here+'/dl/*')+glob.glob(here+'/dlw/*')):
    k=os.path.splitext(os.path.basename(f))[0]; o=f'{here}/npy/{k}.npy'
    if os.path.exists(o): continue
    try:
        s=aud.Sound(f); sr=s.specs[0]
        if s.length>70*sr and s.length>0: s=s.limit(5,75)
        d=s.data()
        m=d.mean(axis=1) if d.ndim>1 else d
        if d.ndim>1 and np.sqrt((m**2).mean())<0.35*np.sqrt((d[:,0]**2).mean()): m=d[:,0]
        m=m.astype(np.float32)
        if sr!=44100:
            if sr>44100:
                t=np.arange(-32,33); h=np.sinc(t*40000/sr)*np.hanning(65); h/=h.sum(); m=np.convolve(m,h,'same')
            n=int(len(m)*44100/sr); m=np.interp(np.arange(n)*sr/44100,np.arange(len(m)),m)
        np.save(o,m.astype(np.float32))
    except Exception as e: print('ERR',k,e)
print('npy',len(os.listdir(here+'/npy')))
