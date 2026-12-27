"""The axe in a tree. Run after dec.py on a folder with dl/<freesound id>.mp3:
   python axe.py <folder with npy/> <assets/audio>
Real strokes on a standing tree (401730, 706978), each kept whole: one blow, one short echo of the wood round it.
A low knock (753925, below 170 Hz) gives the weight that a small recorder loses. Sources: docs/SUNETE.md."""
import sys, os, glob
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cook
from cook import *
cook.HERE, OUT = sys.argv[1], sys.argv[2]

def stroke(k, at, long=.55):
    """one blow: its loudest moment is at `at` seconds; it ends before the next begins"""
    x = src(k); i = int(at * SR); w = x[i - int(.05 * SR):i + int(.05 * SR)]
    e = env(w, 44); a = i - int(.05 * SR) + int(np.argmax(e > e.max() * .16)) * 44 - 90
    return fade(x[a:a + int(long * SR)], .002, .22)

body = [filt(stroke(753925, t, .3), 45, 170) for t in (1.85, 4.45, 5.88, 7.99, 9.63)]
trunk = [stroke(401730, t) for t in (2.95, 3.63, 4.28, 13.74, 14.22, 12.79)]
crisp = [stroke(706978, t, .5) for t in (4.46, 6.64, 14.07)]
chop = mix(trunk, body, -11) + mix(crisp, body[2:], -8)
glance = [stroke(767325, t, .35) for t in (1.40, 7.55, 9.40, 11.36)]
for name, takes, lv, lo in (('Axe_Chop', chop, -13, 48), ('Axe_Glance', glance, -16, 110)):
    for f in glob.glob(f'{OUT}/SFX_{name}_*.wav'): os.remove(f)
    for i, x in enumerate(takes, 1): save(f'{OUT}/SFX_{name}_{i:02d}.wav', shot(x, lv, lo))
    print(name, len(takes), ['%.2f' % (len(x) / SR) for x in takes])
