"""Read/write Krita tiled paint layer data."""
import numpy as np

T = 64


def lzf_decompress(src, out_len):
    out = bytearray()
    i = 0
    n = len(src)
    while i < n:
        ctrl = src[i]; i += 1
        if ctrl < 32:
            ln = ctrl + 1
            out += src[i:i + ln]; i += ln
        else:
            ln = ctrl >> 5
            ref = len(out) - ((ctrl & 0x1f) << 8) - 1
            if ln == 7:
                ln += src[i]; i += 1
            ref -= src[i]; i += 1
            ln += 2
            for k in range(ln):
                out.append(out[ref + k])
    assert len(out) == out_len, (len(out), out_len)
    return bytes(out)


def read_layer(path, w, h):
    """Return HxWx4 BGRA array."""
    data = open(path, "rb").read()
    img = np.zeros((h, w, 4), np.uint8)
    pos = 0
    hdr = {}
    for _ in range(5):
        e = data.index(b"\n", pos); k, v = data[pos:e].decode().split(" "); hdr[k] = int(v); pos = e + 1
    for _ in range(hdr["DATA"]):
        e = data.index(b"\n", pos)
        x, y, comp, size = data[pos:e].decode().split(","); x, y, size = int(x), int(y), int(size); pos = e + 1
        blob = data[pos:pos + size]; pos += size
        raw = lzf_decompress(blob[1:], T * T * 4) if blob[0] == 1 else blob[1:]
        tile = np.frombuffer(raw, np.uint8).reshape(4, T, T).transpose(1, 2, 0)  # planar -> interleaved
        ys, xs = slice(max(y, 0), min(y + T, h)), slice(max(x, 0), min(x + T, w))
        img[ys, xs] = tile[ys.start - y:ys.stop - y, xs.start - x:xs.stop - x]
    return img


def write_layer(path, rgba):
    """rgba: HxWx4 RGBA uint8. Writes uncompressed planar BGRA tiles, skipping empty ones."""
    h, w = rgba.shape[:2]
    bgra = rgba[..., [2, 1, 0, 3]]
    tiles = []
    for y in range(0, h, T):
        for x in range(0, w, T):
            t = np.zeros((T, T, 4), np.uint8)
            part = bgra[y:y + T, x:x + T]
            t[:part.shape[0], :part.shape[1]] = part
            if not t.any():
                continue
            # flag 0 = RAW: Krita stores raw tiles interleaved (only LZF data is channel-planar)
            tiles.append((x, y, b"\x00" + t.tobytes()))
    out = bytearray(f"VERSION 2\nTILEWIDTH {T}\nTILEHEIGHT {T}\nPIXELSIZE 4\nDATA {len(tiles)}\n".encode())
    for x, y, blob in tiles:
        out += f"{x},{y},LZF,{len(blob)}\n".encode() + blob
    open(path, "wb").write(out)
