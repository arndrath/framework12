import numpy as np, json
from PIL import Image
from scipy import ndimage as nd
d=json.load(open('duck.json'))
for r in d:
    a=np.asarray(Image.open(f'/tmp/kt/f{r["t"]:04d}.png').convert('RGB')).astype(int)
    mx,mn=a.max(2),a.min(2)
    sh=(mx>=44)&(mx<=60)&(mx-mn<8)
    sh=nd.binary_opening(sh,iterations=2)
    lab,n=nd.label(sh); i=np.argmax(nd.sum(sh,lab,range(1,n+1)))+1
    ys,xs=np.nonzero(lab==i)
    r['shadow']=[int(xs.min()),int(ys.min()),int(xs.max()),int(ys.max())]
    dark=mx<60
    body=nd.binary_fill_holes(nd.binary_closing(dark,iterations=4))
    lab,n=nd.label(body); i=np.argmax(nd.sum(body,lab,range(1,n+1)))+1
    m=lab==i; ys,xs=np.nonzero(m)
    r['bbox']=[int(xs.min()),int(ys.min()),int(xs.max()),int(ys.max())]; r['top']=int(ys.min())
    # head: eye = small dark blob near beak
    # body tilt: principal axis of filled body above y of feet top
    cut=m.copy(); cut[min(f['ymin'] for f in r['feet']):]=False
    ys,xs=np.nonzero(cut); c=np.cov(np.vstack([xs,ys])); w,v=np.linalg.eigh(c); ax=v[:,1]
    if ax[1]>0: ax=-ax
    r['tilt']=float(np.degrees(np.arctan2(ax[0],-ax[1])))
    r['bodyc']=[float(xs.mean()),float(ys.mean())]
    print(r['t'],'bbox',r['bbox'],'shadow',r['shadow'],'tilt',round(r['tilt'],1),'bodyc',[round(x) for x in r['bodyc']],'beak',round(r['beak']['cx']),round(r['beak']['cy']))
json.dump(d,open('duck.json','w'),indent=1)
