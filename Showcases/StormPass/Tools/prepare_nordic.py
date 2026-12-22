"""Prepare the user's specific offline Nordic scans for the Storm Pass resource bundle."""
import argparse
import io
import json
import struct
import tempfile
import zipfile
from pathlib import Path

from PIL import Image, ImageChops

# Indices are shared with Nordic.swift and the material atlas in StormShader.swift.
SLOTS = (
    "vlkhcbxia", "ueyoebmia", "uldlfcwja", "qjctz2",
    "uktjfiu", "ulznddxva", "ukohbbi", "ve3qdhmqx",
    "zcoobd1", "zcgnbgy", "zcgmefc", "xiembdz", "zcoobgh",
)
TILE = 1024


def read_image(archive, *suffixes, size=TILE):
    name, = [name for name in archive.namelist()
             if name.lower().endswith(suffixes) and "billboard" not in name.lower()]
    with Image.open(io.BytesIO(archive.read(name))) as source:
        return source.resize((size, size), Image.Resampling.LANCZOS)


def maps(archive, slot):
    base = read_image(archive, "_b-o.png" if slot < 3 else "_b.png", "_basecolor.jpg", "_albedo.jpeg")
    normal = read_image(archive, "_n.png", "_normal.jpg", "_normal.jpeg")
    if slot in (3, 8, 9):
        rough = read_image(archive, "_roughness.jpg").convert("L")
        mask = read_image(archive, "_opacity.jpg" if slot == 3 else "_ao.jpg").convert("L")
    elif slot < 3:
        rough = read_image(archive, "_ort.png").getchannel(1)
        mask = base.getchannel("A")
    else:
        orm = read_image(archive, "_orm.png")
        mask, rough = orm.split()[:2]
    base = base.convert("RGB")
    base.putalpha(mask)
    return base, Image.merge("RGB", (*normal.split()[:2], rough))


def accessor(model, data, index):
    info = model["accessors"][index]
    view = model["bufferViews"][info["bufferView"]]
    offset = view.get("byteOffset", 0) + info.get("byteOffset", 0)
    width = {"SCALAR": 1, "VEC2": 2, "VEC3": 3}[info["type"]]
    item = struct.Struct("<" + str(width) + {5123: "H", 5125: "I", 5126: "f"}[info["componentType"]])
    step = view.get("byteStride", item.size)
    return [item.unpack_from(data, offset + i * step) for i in range(info["count"])]


def meshes(archive, slot):
    # The nonUE foliage file uses the source atlas UVs. Only choose real clumps.
    path, = [p for p in archive.namelist() if p.endswith(".gltf") and (slot >= 4 or p.startswith("standard/"))]
    model = json.loads(archive.read(path))
    binary, = [p for p in archive.namelist() if p.endswith(".bin")]
    data = archive.read(binary)
    for mesh in model["meshes"]:
        name = mesh.get("name", "")
        if slot < 3 and "_LOD" in name:
            continue
        part, = mesh["primitives"]
        attrs = part["attributes"]
        pos = accessor(model, data, attrs["POSITION"])
        uv = accessor(model, data, attrs["TEXCOORD_0"])
        indices = [i for i, in accessor(model, data, part["indices"])]
        normal = accessor(model, data, attrs["NORMAL"]) if "NORMAL" in attrs else None
        # Megascans plant nodes and the UE beach stones rotate +90 degrees about X.
        rotate = slot < 3 or slot == 5
        vertices = bytearray()
        for i, ((x, y, z), (u, v)) in enumerate(zip(pos, uv, strict=True)):
            if rotate:
                y, z = -z, y
            if normal:
                a, b, c = normal[i]
                if rotate:
                    b, c = -c, b
            else:
                a, b, c = x * .027, 1, z * .027
            vertices.extend(struct.pack("<8f", x * .01, y * .01, z * .01, a, b, c,
                                        max(0, min(1, u)), max(0, min(1, v))))
        if len(indices) % 3 or max(indices) >= len(pos):
            raise ValueError(f"Bad indices for {name}")
        yield struct.pack("<III", slot, len(pos), len(indices)) + vertices + struct.pack(f"<{len(indices)}I", *indices)


def prepare(folder, destination):
    def source(asset):
        path, = [p for p in folder.glob("*.zip") if asset in p.name.lower()]
        print(path.name, flush=True)
        return zipfile.ZipFile(path)

    atlas = Image.new("RGBA", (TILE * 4, TILE * 4))
    surface = Image.new("RGB", atlas.size, (128, 128, 192))
    with (destination / "coast.mesh").open("wb") as stream:
        stream.write(b"SPN1")
        for slot, asset in enumerate(SLOTS):
            with source(asset) as archive:
                xy = (slot % 4 * TILE, slot // 4 * TILE)
                base, detail = maps(archive, slot)
                atlas.paste(base, xy)
                surface.paste(detail, xy)
                if slot < 8 and slot != 3:
                    stream.writelines(meshes(archive, slot))
    atlas.save(destination / "coast.png", compress_level=2)
    surface.save(destination / "detail.jpg", quality=96, subsampling=0)
    with source("sfdjeaga_4k_ue_high") as ue, source("sfdjeaga_4k.zip") as moss:
        colour = read_image(ue, "_b.png", size=2048).convert("RGB")
        relief = read_image(moss, "_ao.jpg", size=2048).convert("L")
        height = read_image(ue, "_h.png", size=2048).convert("L")
        shade = Image.blend(relief, height, .26).point(lambda x: 138 + .45 * x)
        colour = ImageChops.multiply(colour, Image.merge("RGB", (shade,) * 3))
        # Match the scene's moss reflectance range, retaining the Nordic scan variation.
        colour = colour.point(lambda x: min(255, max(0, 1.87 * x - 10)))
        colour.save(destination / "tundra.jpg", quality=96, subsampling=0)
        read_image(moss, "_normal.jpg", size=2048).save(destination / "tundra_n.jpg", quality=96, subsampling=0)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    target = Path(__file__).resolve().parents[1] / "Sources" / "StormPass" / "Scans" / "Nordic"
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(dir=target.parent) as temp:
        prepare(args.folder, Path(temp))
        target.mkdir(exist_ok=True)
        for file in Path(temp).iterdir():
            file.replace(target / file.name)
