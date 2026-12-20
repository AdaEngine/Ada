"""One local TripoSR forward pass. Import GPU dependencies only after preflight."""

import csv
import hashlib
import importlib.util
import io
import os
import time
from pathlib import Path

with (Path(__file__).parent / "research/artifacts.csv").open(encoding="utf-8", newline="") as stream:
    ARTIFACTS = {item["artifact"]: item for item in csv.DictReader(stream)}
REVISION = ARTIFACTS["TripoSR"]["revision"]
WEIGHTS = ARTIFACTS["model.ckpt"]["revision"]
DINO = ARTIFACTS["DINO"]["revision"]


def verify(path, expected):
    with path.open("rb") as stream:
        if hashlib.file_digest(stream, "sha256").hexdigest() != expected:
            raise ValueError(f"Unexpected revision of {path.name}")


def prepare(weights):
    for name in ("model.ckpt", "config.yaml"):
        verify(weights / name, ARTIFACTS[name]["sha256"])
    hub = weights.resolve() / "hf" / "hub"
    encoder = hub / "models--facebook--dino-vitb16"
    if (encoder / "refs/main").read_text().strip() != DINO:
        raise ValueError("Unexpected DINO encoder revision")
    verify(encoder / "snapshots" / DINO / "config.json", ARTIFACTS["DINO"]["sha256"])
    location = importlib.util.find_spec("tsr")
    if not location or not location.submodule_search_locations or len(location.submodule_search_locations) != 1:
        raise ImportError("Set PYTHONPATH to the pinned TripoSR checkout")
    root = Path(next(iter(location.submodule_search_locations)))
    code = hashlib.sha256()
    for path in sorted(root.rglob("*.py"), key=lambda item: item.as_posix()):
        code.update(path.relative_to(root).as_posix().encode() + b"\0")
        code.update(path.read_bytes().replace(b"\r\n", b"\n") + b"\0")
    if code.hexdigest() != ARTIFACTS["TripoSR"]["sha256"]:
        raise ValueError(f"TripoSR source does not match {REVISION}")
    os.environ.update(HF_HUB_OFFLINE="1", TRANSFORMERS_OFFLINE="1", HF_HUB_CACHE=str(hub),
                      HF_HUB_DISABLE_TELEMETRY="1", HF_HOME=str(hub.parent))


def reference(data):
    from PIL import Image

    try:
        source = Image.open(io.BytesIO(data), formats=["PNG"])
    except Image.DecompressionBombError as exc:
        raise ValueError("PNG exceeds the image safety limit") from exc
    with source:
        if source.width != source.height or not 64 <= source.width <= 2048:
            raise ValueError("Expected a square PNG between 64 and 2048 pixels")
        rgba = source.convert("RGBA")
        if rgba.getchannel("A").getextrema()[1] == 0:
            raise ValueError("Empty alpha mask")
        result = Image.new("RGB", rgba.size, (128, 128, 128))
        result.paste(rgba, mask=rgba.getchannel("A"))
        return result


def vit_key(key):
    """Translate only the original image encoder names to Transformers 5."""
    prefix = "image_tokenizer.model.encoder.layer."
    if not key.startswith(prefix):
        return key
    layer, name = key.removeprefix(prefix).split(".", 1)
    suffix, parameter = name.rsplit(".", 1)
    current = {
        "attention.attention.query": "attention.q_proj",
        "attention.attention.key": "attention.k_proj",
        "attention.attention.value": "attention.v_proj",
        "attention.output.dense": "attention.o_proj",
        "intermediate.dense": "mlp.fc1",
        "output.dense": "mlp.fc2",
    }
    return f"image_tokenizer.model.layers.{layer}.{current.get(suffix, suffix)}.{parameter}"


def reconstruct(image, weights, report):
    import numpy as np
    import torch
    from omegaconf import OmegaConf
    from skimage.measure import marching_cubes
    from tsr.utils import ImagePreprocessor, find_class

    # Load the six upstream components directly. The original CLI also imports
    # a compiled torchmcubes extension, which this CPU surface extraction avoids.
    config = OmegaConf.load(weights / "config.yaml")
    OmegaConf.resolve(config)
    names = ("image_tokenizer", "tokenizer", "backbone", "post_processor", "decoder", "renderer")
    model = torch.nn.ModuleDict({
        key: find_class(config[key + "_cls"])(config[key]) for key in names
    })
    state = torch.load(weights / "model.ckpt", map_location="cpu", weights_only=True)
    model.load_state_dict({vit_key(key): value for key, value in state.items()}, strict=True)
    del state
    model.eval().to("cuda")
    model.renderer.set_chunk_size(8192)
    tensor = ImagePreprocessor()(image, config.cond_image_size).to("cuda")
    embeddings = model.image_tokenizer(tensor.permute(0, 3, 1, 2)[:, None])
    tokens = model.backbone(model.tokenizer(1), encoder_hidden_states=embeddings[:, 0].transpose(1, 2))
    code = model.post_processor(model.tokenizer.detokenize(tokens))[0]
    size = report["resolution"]
    radius = model.renderer.cfg.radius
    coords = torch.linspace(-radius, radius, size, device="cuda")
    points = torch.cartesian_prod(coords, coords, coords)

    def query(xyz):
        return model.renderer.query_triplane(model.decoder, xyz, code)

    field = query(points)["density_act"].reshape(size, size, size).cpu().numpy()
    vertices, faces, _, _ = marching_cubes(field, level=25, allow_degenerate=False)
    vertices = np.ascontiguousarray(vertices * (2 * radius / (size - 1)) - radius)

    def colors(xyz):
        points = torch.as_tensor(np.ascontiguousarray(xyz), dtype=torch.float32, device="cuda")
        return query(points)["color"].cpu().numpy()

    return vertices, faces, colors


def run(data, weights, out, report):
    start = time.perf_counter()
    prepare(weights)
    image = reference(data)
    import torch
    from mesh import export

    if not torch.cuda.is_available():
        raise RuntimeError("CUDA unavailable. Check the NVIDIA driver and CUDA PyTorch build.")
    torch.manual_seed(report["seed"])
    torch.cuda.reset_peak_memory_stats()
    report.update(device=torch.cuda.get_device_name(), torch=torch.__version__, cuda=torch.version.cuda)
    report["prepare_s"] = time.perf_counter() - start
    with torch.inference_mode():
        start = time.perf_counter()
        vertices, faces, colors = reconstruct(image, weights, report)
        report["inference_s"] = time.perf_counter() - start
        start = time.perf_counter()
        result = export(vertices, faces, colors, out, report)
        report["postprocess_s"] = time.perf_counter() - start
        report["peak_allocated_bytes"] = torch.cuda.max_memory_allocated()
        return result
