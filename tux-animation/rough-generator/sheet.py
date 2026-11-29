import sys
from PIL import Image
d=sys.argv[1]; over=len(sys.argv)>2
ims=[]
for t in range(12):
    tux=Image.open(f'{d}/tux_{t:02d}.png').convert('RGBA')
    bg=Image.open(f'/tmp/kt/f{t:04d}.png').convert('RGBA') if over else Image.new('RGBA',(1000,1000),'white')
    if over: bg=Image.blend(Image.new('RGBA',(1000,1000),'white'),bg,0.35)
    bg.alpha_composite(tux); ims.append(bg.resize((300,300)))
s=Image.new('RGBA',(1800,600),'white')
for i,im in enumerate(ims): s.paste(im,((i%6)*300,(i//6)*300))
s.save(f'{d}/sheet{"_over" if over else ""}.png')
