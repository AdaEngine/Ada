# Local baseline and reproducibility

## Host observation, 2026-12-19

Windows, Python 3.12.10, RTX 4070 with 12,282 MiB VRAM, roughly 8 GiB free at initial inspection. Ubuntu WSL 2 also saw the GPU. Blender 5.3 produced the reference. These are host observations, not minimum requirements.

| Candidate | Primary sources | Constraint |
| --- | --- | --- |
| TripoSR | [code at the tested revision](https://github.com/VAST-AI-Research/TripoSR/tree/107cefdc244c39106fa830359024f6a2f1c78871), [checkpoint](https://huggingface.co/stabilityai/TripoSR/tree/5b521936b01fbe1890f6f9baed0254ab6351c04a) | Authors estimate about 6 GB for default inference. MIT. This baseline uses a different mesh extractor. |
| TRELLIS.2 | [training and inference](https://github.com/microsoft/TRELLIS.2), [pipeline](https://huggingface.co/microsoft/TRELLIS.2-4B/blob/main/pipeline.json) | Upstream targets Linux with at least 24 GB for inference. Its example uses WebP, so export core PNG/JPEG for Ada. Check [RMBG terms](https://huggingface.co/briaai/RMBG-2.0) and [DINOv3 terms](https://huggingface.co/facebook/dinov3-vitl16-pretrain-lvd1689m) separately before deployment. |

## Online preparation

**Research environment only.** The exact CUDA build below reproduces the local measurement. A 2026-12-19 audit of 73 installed packages skipped the two CUDA wheels because their versions include a local suffix. A separate advisory query for the base releases reported nine findings on torch 2.8.0. Their applicability to this offline path has not been determined. Keep the environment isolated, use only the verified checkpoint and do not deploy this stack as a service. A supported newer GPU stack needs its own audit and repeat measurement before distribution.

Use a fresh directory, a trusted upstream checkout and the package indexes below. Run once in PowerShell from the repository root. This downloads several GB. The Python environment is private to this experiment. Keep PYTHONPATH limited to the trusted code directory.

```powershell
$r = "$PWD/.build-tools/ada3d-047"
New-Item -ItemType Directory -Force "$r/weights" | Out-Null
git clone https://github.com/VAST-AI-Research/TripoSR.git "$r/TripoSR"
git -C "$r/TripoSR" checkout --detach 107cefdc244c39106fa830359024f6a2f1c78871
uv venv --python 3.12 "$r/venv"
$py = "$r/venv/Scripts/python.exe"
uv pip install --python $py --index https://download.pytorch.org/whl/cu128 "torch==2.8.0+cu128" "torchvision==0.23.0+cu128"
uv pip install --python $py -r Ada3D/requirements.txt
$hf = 'https://huggingface.co/stabilityai/TripoSR/resolve/5b521936b01fbe1890f6f9baed0254ab6351c04a'
curl.exe -fsSL "$hf/config.yaml" -o "$r/weights/config.yaml"
curl.exe -fsSL "$hf/model.ckpt" -o "$r/weights/model.ckpt"
$env:HF_HOME = "$r/weights/hf"
& $py -c "from huggingface_hub import hf_hub_download; print(hf_hub_download('facebook/dino-vitb16','config.json'))"
```

Check each command's exit status. The [DINO configuration](https://huggingface.co/facebook/dino-vitb16/blob/f205d5d8e640a89a2b8ef0369670dfc37cc07fc2/config.json) must resolve to the revision in [artifacts.csv](artifacts.csv). The loader checks weights, configurations and the TripoSR source digest. The latter covers all Python files under tsr sorted by relative POSIX path. Each entry consists of the path, a zero byte, LF-normalized content and another zero byte. Install from trusted sources only.

## Offline execution

Follow the [walkthrough](../README.md). A 128 cubed density grid and threshold 25 feed CPU marching cubes. Simplification happens before querying final vertex colors. The saved raw PLY is geometry after initial cleanup and before simplification, in the provider's Z-up coordinates. The GLB uses linear vertex colors and a default nonmetallic material. It has no UV atlas, PBR texture maps, rig or collision mesh. Use the existing [native GLB workflow](../../Tools/3DAssets/README.md) to check handoff.

A missing CUDA build or insufficient free GPU memory is a failed attempt. No cloud fallback exists. Timing includes loading in each invocation. Peak memory is the PyTorch allocator peak, not total GPU usage. No paid compute or training is part of this test.
