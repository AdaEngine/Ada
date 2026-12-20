"""Convert TripoSR's Z-up sample grid into one self-contained static game prop."""

import numpy as np
import trimesh


def geometry(vertices, faces):
    vertices = np.asarray(vertices, dtype=np.float64)
    faces = np.asarray(faces)
    if (vertices.ndim != 2 or vertices.shape[1] != 3 or not len(vertices)
            or not np.isfinite(vertices).all() or faces.ndim != 2 or faces.shape[1] != 3
            or not len(faces) or faces.dtype.kind not in "iu" or faces.min() < 0
            or faces.max() >= len(vertices)):
        raise ValueError("Invalid triangle geometry")
    mesh = trimesh.Trimesh(vertices, faces, process=False)
    mesh.update_faces(mesh.nondegenerate_faces() & mesh.unique_faces())
    mesh.remove_unreferenced_vertices()
    if not len(mesh.faces):
        raise ValueError("No nondegenerate triangles")
    mesh.fix_normals(multibody=True)
    return mesh


def material(tree):
    tree["materials"] = [{"pbrMetallicRoughness": {"metallicFactor": 0.0, "roughnessFactor": 0.8}}]
    primitive = tree["meshes"][0]["primitives"][0]
    primitive["material"] = 0
    if not {"COLOR_0", "NORMAL", "POSITION"} <= primitive["attributes"].keys():
        raise ValueError("Missing color, normal or position stream")
    for index in primitive["attributes"].values():
        tree["bufferViews"][tree["accessors"][index]["bufferView"]]["target"] = 34962
    indices = tree["accessors"][primitive["indices"]]
    tree["bufferViews"][indices["bufferView"]]["target"] = 34963


def export(vertices, faces, colors, out, report):
    raw = geometry(vertices, faces)
    report["raw_triangles"] = len(raw.faces)
    raw.export(out / "raw.ply")
    budget = report["max_triangles"]
    if len(raw.faces) > budget:
        simplified = raw.simplify_quadric_decimation(face_count=budget)
        mesh = geometry(simplified.vertices, simplified.faces)
    else:
        mesh = raw
    if len(mesh.faces) > budget:
        raise ValueError("Triangle budget exceeded after simplification")
    rgb = colors(mesh.vertices)
    if rgb.shape != mesh.vertices.shape or not np.isfinite(rgb).all():
        raise ValueError("Invalid vertex colors")
    rgb = np.clip(rgb, 0, 1)
    linear = np.where(rgb <= 0.04045, rgb / 12.92, ((rgb + 0.055) / 1.055) ** 2.4)
    mesh.visual.vertex_colors = np.rint(linear * 255).astype(np.uint8)
    # Right-handed rotation. Source +Z becomes +Y, and +Y becomes -Z.
    mesh.vertices = mesh.vertices[:, [0, 2, 1]] * [1, 1, -1]
    if mesh.extents[1] <= 0:
        raise ValueError("Zero mesh height")
    center = mesh.bounds.mean(axis=0)
    center[1] = mesh.bounds[0, 1]
    mesh.apply_translation(-center)
    mesh.apply_scale(report["height_m"] / mesh.extents[1])
    if not np.isfinite(mesh.vertex_normals).all() or np.any(np.linalg.norm(mesh.vertex_normals, axis=1) < 0.99):
        raise ValueError("Invalid vertex normals")
    report.update(triangles=len(mesh.faces), bounds_m=mesh.bounds.tolist(),
                  appearance="linear vertex colors, default nonmetal material")
    return trimesh.exchange.gltf.export_glb(mesh, include_normals=True, tree_postprocessor=material)
