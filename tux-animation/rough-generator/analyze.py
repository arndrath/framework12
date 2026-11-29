import numpy as np, json
from PIL import Image
from scipy import ndimage as nd
res=[]
for t in range(13):
    a=np.asarray(Image.open(f'/tmp/kt/f{t:04d}.png').convert('RGBA')).astype(int)
    R,G,B,A=a[...,0],a[...,1],a[...,2],a[...,3]
    orange=(R>200)&(G>60)&(G<170)&(B<80)&(A>0)
    yellow=(R>180)&(G>170)&(B<120)&(A>0)
    shadow=(abs(R-G)<12)&(abs(G-B)<12)&(R>40)&(R<110)&(A>0)
    dark=(R<50)&(G<50)&(B<50)&(A>200)
    white=(R>230)&(G>230)&(B>230)&(A>200)
    lab,n=nd.label(orange); sizes=nd.sum(orange,lab,range(1,n+1))
    feet=[]
    for i in np.argsort(sizes)[::-1][:2]:
        ys,xs=np.nonzero(lab==i+1)
        feet.append(dict(cx=float(xs.mean()),cy=float(ys.mean()),xmin=int(xs.min()),xmax=int(xs.max()),ymin=int(ys.min()),ymax=int(ys.max()),area=int(len(xs))))
    ys,xs=np.nonzero(yellow); beak=dict(cx=float(xs.mean()),cy=float(ys.mean()))
    body=dark|white; body[orange]=False
    lab2,n2=nd.label(nd.binary_closing(dark|white,iterations=3)); big=np.argmax(nd.sum(np.ones_like(lab2),lab2,range(1,n2+1)))+1
    ys,xs=np.nonzero(lab2==big)
    sy,sx=np.nonzero(shadow)
    res.append(dict(t=t,feet=sorted(feet,key=lambda f:f['cx']),beak=beak,top=int(ys.min()),
      bbox=[int(xs.min()),int(ys.min()),int(xs.max()),int(ys.max())],
      shadow=[int(sx.min()),int(sy.min()),int(sx.max()),int(sy.max())] if len(sx) else None))
json.dump(res,open('duck.json','w'),indent=1)
for r in res:
    print(r['t'],'top',r['top'],'bbox',r['bbox'],'beak',round(r['beak']['cx']),round(r['beak']['cy']),'shadow',r['shadow'])
    for f in r['feet']: print('   foot',{k:round(v) for k,v in f.items()})
