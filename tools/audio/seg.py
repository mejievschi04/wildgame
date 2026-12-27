import numpy as np
SR=44100
def env(x,h=220):
    n=len(x)//h; return np.sqrt((x[:n*h].reshape(n,h)**2).mean(1)+1e-12)
def segs(x,drop=26,gap=.09,minlen=.03):
    """[start,end] in samples of the sounding stretches"""
    e=20*np.log10(env(x)); e=np.convolve(e,np.ones(3)/3,'same'); pk=np.percentile(e,99.7); fl=np.percentile(e,10)
    th=max(pk-drop,fl+min(8,(pk-fl)*.35)); on=e>th; out=[]; i=0; g=int(gap*200)
    while i<len(on):
        if on[i]:
            j=i; q=0
            while j<len(on) and q<g:
                q=0 if on[j] else q+1; j+=1
            out.append((i,j-q)); i=j
        else: i+=1
    return [(a*220,b*220) for a,b in out if b-a>=minlen*200]
def cen(x):
    F=np.abs(np.fft.rfft(x*np.hanning(len(x)))); f=np.fft.rfftfreq(len(x),1/SR); return (F**2*f).sum()/((F**2).sum()+1e-12)
