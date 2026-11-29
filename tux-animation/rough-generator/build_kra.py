"""Build TuxWalk_rough.kra: duck reference + animated Tux rough + empty working layers."""
import sys, uuid, zipfile, shutil
from pathlib import Path
import numpy as np
from PIL import Image
sys.path.insert(0, str(Path(__file__).parent))
from kra import write_layer

SRC = Path("/tmp/kra")  # extracted TuxWalk_setup.kra
FRAMES = Path(sys.argv[1])
OUT = Path(sys.argv[2])
NAME = "TuxWalk_rough"
W = H = 1000
N = 12

build = Path("/tmp/kra_build"); shutil.rmtree(build, ignore_errors=True)
L = build / NAME / "layers"; L.mkdir(parents=True)
icc = (SRC / "TuxWalk_setup/layers/layer2.icc").read_bytes()
empty = np.zeros((H, W, 4), np.uint8)
ZERO = b"\x00\x00\x00\x00"


def kf_xml(names):
    rows = "".join(f'  <keyframe frame="{n}" color-label="0" time="{t}">\n   <offset x="0" y="0" type="point"/>\n  </keyframe>\n'
                   for t, n in enumerate(names))
    return ('<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE keyframes PUBLIC \'-//KDE//DTD krita-keyframes 1.0//EN\' '
            '\'http://www.calligra.org/DTD/krita-keyframes-1.0.dtd\'>\n<keyframes xmlns="http://www.calligra.org/DTD/krita-keyframes">\n'
            f' <channel name="content">\n{rows} </channel>\n</keyframes>\n')


def still(fname, rgba):
    write_layer(L / fname, rgba)
    (L / f"{fname}.defaultpixel").write_bytes(ZERO)
    (L / f"{fname}.icc").write_bytes(icc)


layers = []  # top to bottom


def add(name, fname, opacity=255, locked=0, keyframes=False, label=0):
    attrs = dict(name=name, filename=fname, opacity=opacity, locked=locked, visible=1, x=0, y=0, colorlabel=label,
                 intimeline=1, onionskin=0, nodetype="paintlayer", colorspacename="RGBA", compositeop="normal",
                 channelflags="", channellockflags="", collapsed=0, uuid="{%s}" % uuid.uuid4())
    if keyframes:
        attrs["keyframes"] = f"{fname}.keyframes.xml"
    layers.append("   <layer " + " ".join(f'{k}="{v}"' for k, v in attrs.items()) + "/>")


# empty working layers on top
for i, nm in enumerate(["Lineart", "Color", "Shadow"]):
    fn = f"layer{10 + i}"; still(fn, empty); add(nm, fn)

# animated Tux rough
names = []
for t in range(N):
    fn = "layer20" if t == 0 else f"layer20.f{t}"
    rgba = np.asarray(Image.open(FRAMES / f"tux_{t:02d}.png").convert("RGBA"))
    write_layer(L / fn, rgba); (L / f"{fn}.defaultpixel").write_bytes(ZERO)
    names.append(fn)
(L / "layer20.icc").write_bytes(icc)
(L / "layer20.keyframes.xml").write_text(kf_xml(names))
add("Tux rough", "layer20", opacity=255, keyframes=True, label=4)

# duck reference: reuse original keyframe tiles untouched
for f in (SRC / "TuxWalk_setup/layers").glob("layer2*"):
    shutil.copy(f, L / f.name.replace("layer2", "layer30", 1))
kx = (SRC / "TuxWalk_setup/layers/layer2.keyframes.xml").read_text()
(L / "layer30.keyframes.xml").write_text(kx.replace('frame="layer2', 'frame="layer30'))
add("Duck reference", "layer30", opacity=77, locked=1, keyframes=True, label=8)

# white background
bg = np.full((H, W, 4), 255, np.uint8); still("layer40", bg); add("Background", "layer40", locked=1)

doc = open(SRC / "maindoc.xml").read()
head = doc[:doc.index("<layers>") + len("<layers>")].replace('name="TuxWalk_setup"', f'name="{NAME}"')
tail = doc[doc.index("</layers>"):]
tail = tail.replace('<range type="timerange" from="0" to="12"/>', f'<range type="timerange" from="0" to="{N - 1}"/>')
(build / "maindoc.xml").write_text(head + "\n" + "\n".join(layers) + "\n  " + tail)
(build / "documentinfo.xml").write_text(
    (SRC / "documentinfo.xml").read_text().replace("<title>TuxWalk_setup</title>", f"<title>{NAME}</title>")
    .replace("<initial-creator>Unknown</initial-creator>", "<initial-creator>Arnd Rath</initial-creator>"))

# previews from frame 0 composite
comp = Image.new("RGBA", (W, H), "white")
comp.alpha_composite(Image.open(FRAMES / "tux_00.png").convert("RGBA"))
comp.save(build / "mergedimage.png")
p = comp.copy(); p.thumbnail((256, 256)); p.save(build / "preview.png")

with zipfile.ZipFile(OUT, "w") as z:
    z.writestr(zipfile.ZipInfo("mimetype"), "application/x-krita", compress_type=zipfile.ZIP_STORED)
    for f in sorted(build.rglob("*")):
        if f.is_file():
            z.write(f, f.relative_to(build).as_posix(), compress_type=zipfile.ZIP_DEFLATED)
print("wrote", OUT)
