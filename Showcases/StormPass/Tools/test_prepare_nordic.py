import io
import json
import struct
import unittest
import zipfile

from prepare_nordic import meshes


class NordicPackTests(unittest.TestCase):
    def pack(self, last_index):
        # Interleaved position/UV with an explicit stride, +90 degree UE node.
        samples = [
            (0., 0., 0., 0., 1.),
            (10., 0., 0., 1., 1.),
            (0., 20., -50., .25, 0.),
        ]
        data = b"".join(struct.pack("<5f", *s) for s in samples)
        data += struct.pack("<3H", 0, 1, last_index)
        primitive = {"attributes": {"POSITION": 0, "TEXCOORD_0": 1}, "indices": 2}
        gltf = {
            "bufferViews": [{"byteStride": 20}, {"byteOffset": 60}],
            "accessors": [
                {"bufferView": 0, "count": 3, "componentType": 5126, "type": "VEC3"},
                {"bufferView": 0, "count": 3, "componentType": 5126, "type": "VEC2", "byteOffset": 12},
                {"bufferView": 1, "count": 3, "componentType": 5123, "type": "SCALAR"},
            ],
            "meshes": [{"name": name, "primitives": [primitive]} for name in ("Plant", "Plant_LOD1")],
        }
        with zipfile.ZipFile(io.BytesIO(), "w") as archive:
            archive.writestr("standard/plant.gltf", json.dumps(gltf))
            archive.writestr("plant.bin", data)
            return list(meshes(archive, 1))

    def test_plant_scale_axis_uv_and_lod(self):
        block, = self.pack(2)
        self.assertEqual(struct.unpack_from("<3I", block), (1, 3, 3))
        tip = struct.unpack_from("<8f", block, 12 + 64)
        self.assertAlmostEqual(tip[1], .5)
        self.assertAlmostEqual(tip[2], .2)
        self.assertEqual(tip[6:], (.25, 0.))
        self.assertEqual(struct.unpack_from("<3I", block, 12 + 96), (0, 1, 2))

    def test_reject_index_outside_vertex_buffer(self):
        with self.assertRaisesRegex(ValueError, "Bad indices"):
            self.pack(3)
