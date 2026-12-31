"""Step 1 of converting a single-file SD1.5 checkpoint (.safetensors) to a diffusers folder."""
import os
import sys
import time
import torch
from diffusers import StableDiffusionPipeline

here = os.path.dirname(os.path.abspath(__file__))
src = sys.argv[1]
out = sys.argv[2]
base_cfg = os.path.join(here, "sd15-diffusers-config")

t0 = time.time()
pipe = StableDiffusionPipeline.from_single_file(
    src,
    config=base_cfg,
    torch_dtype=torch.float32,
    safety_checker=None,
    requires_safety_checker=False,
    local_files_only=True,
)
print("loaded in", round(time.time() - t0, 1), "s", flush=True)
t0 = time.time()
pipe.save_pretrained(out, safe_serialization=True)
print("saved diffusers model to", out, "in", round(time.time() - t0, 1), "s", flush=True)
