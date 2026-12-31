"""OpenVINO (Intel Arc iGPU / XMX) image generation runner for the sd.cpp portable folder.

Drop-in replacement for the old sd-cli.exe generation call:
  * same prompt / negative prompt / steps / cfg / size / seed / count / output pattern
  * supports "<lora:NAME:WEIGHT>" tags in the prompt (uses --lora-model-dir)
  * keeps the model loaded for all images of one run
  * uses OpenVINO GPU plugin (XMX / int8 DPAS) with a persistent kernel cache
"""

import argparse
import contextlib
import os
import random
import re
import sys
import time


@contextlib.contextmanager
def _quiet_stderr(enabled):
    """Temporarily silence C++-level stderr logs (e.g. harmless LoRA 'unused tensor' warnings)."""
    if not enabled:
        yield
        return
    saved = devnull = None
    try:
        saved = os.dup(2)
        devnull = os.open(os.devnull, os.O_WRONLY)
        os.dup2(devnull, 2)
    except OSError:
        if saved is not None:
            os.close(saved)
        if devnull is not None:
            os.close(devnull)
        yield
        return
    try:
        yield
    finally:
        try:
            os.dup2(saved, 2)
        finally:
            os.close(saved)
            os.close(devnull)


def parse_lora_tags(prompt):
    tags = re.findall(r"<lora:([^:>]+):([^>]*)>", prompt, flags=re.IGNORECASE)
    clean = re.sub(r"<lora:[^>]+>", "", prompt, flags=re.IGNORECASE).strip()
    return clean, tags


def find_lora(lora_dir, name):
    if not lora_dir or not os.path.isdir(lora_dir):
        return None
    target = name.strip().lower()
    if target.endswith((".safetensors", ".ckpt")):
        target_stem = os.path.splitext(target)[0]
    else:
        target_stem = target
    matches = []
    for root, _dirs, files in os.walk(lora_dir):
        for fn in files:
            low = fn.lower()
            if not low.endswith((".safetensors", ".ckpt")):
                continue
            stem = os.path.splitext(fn)[0].lower()
            if low == target or stem == target_stem:
                matches.append(os.path.join(root, fn))
    matches.sort(key=len)
    return matches[0] if matches else None


def build_adapter_config(tags, lora_dir, ov_genai):
    adapters = []
    for name, weight in tags:
        path = find_lora(lora_dir, name)
        if path is None:
            print(f"[LoRA][WARN] file not found for '{name}' in {lora_dir or '(no --lora-model-dir)'}; ignored", flush=True)
            continue
        try:
            alpha = float(weight) if str(weight).strip() != "" else 1.0
        except ValueError:
            print(f"[LoRA][WARN] invalid weight '{weight}' for '{name}', using 1.0", flush=True)
            alpha = 1.0
        try:
            adapters.append((ov_genai.Adapter(path), alpha))
            print(f"[LoRA] {os.path.basename(path)}  weight={alpha}", flush=True)
        except Exception as exc:  # noqa: BLE001
            print(f"[LoRA][WARN] cannot load '{path}': {exc}", flush=True)
    if not adapters:
        return None
    cfg = ov_genai.AdapterConfig(ov_genai.AdapterConfig.Mode.MODE_STATIC)
    for adapter, alpha in adapters:
        cfg = cfg.add(adapter, alpha)
    return cfg


def save_image(tensor_data, path):
    import numpy as np
    from PIL import Image

    arr = np.asarray(tensor_data)
    if arr.ndim == 4:  # (1, H, W, 3)
        arr = arr[0]
    if arr.ndim == 3 and arr.shape[0] in (1, 3) and arr.shape[2] not in (1, 3):
        arr = np.transpose(arr, (1, 2, 0))
    if arr.ndim == 3 and arr.shape[2] == 1:
        arr = arr[:, :, 0]
    if arr.dtype != np.uint8:
        if arr.size and float(arr.max()) <= 1.0 + 1e-3:
            arr = arr * 255.0
        arr = np.clip(arr, 0, 255).astype("uint8")
    parent = os.path.dirname(os.path.abspath(path))
    if parent:
        os.makedirs(parent, exist_ok=True)
    Image.fromarray(arr).save(path)


def output_path_for(pattern, index, count):
    if "%" in pattern:
        try:
            return pattern % index
        except (TypeError, ValueError):
            pass
    if count <= 1:
        return pattern
    root, ext = os.path.splitext(pattern)
    return f"{root}_{index:03d}{ext}"


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    ap = argparse.ArgumentParser(description="OpenVINO GenAI text-to-image runner (Intel Arc iGPU / XMX)")
    ap.add_argument("--model-dir", required=True, help="Exported OpenVINO model directory")
    ap.add_argument("--prompt", required=True)
    ap.add_argument("--negative", default="")
    ap.add_argument("--steps", type=int, default=20)
    ap.add_argument("--cfg", type=float, default=7.0)
    ap.add_argument("--width", type=int, default=512)
    ap.add_argument("--height", type=int, default=512)
    ap.add_argument("--seed", type=int, default=-1, help="-1 = random")
    ap.add_argument("--count", type=int, default=1)
    ap.add_argument("--output", required=True, help="Output file or printf-style pattern such as img_%%03d.png")
    ap.add_argument("--device", default="GPU", help="OpenVINO device: GPU (default), CPU, NPU")
    ap.add_argument("--lora-model-dir", default="", help="Folder containing LoRA .safetensors files")
    ap.add_argument("--scheduler", default="euler_a",
                    choices=["euler_a", "euler", "ddim", "lcm", "pndm", "default"],
                    help="Sampler/scheduler (default: euler_a = EulerAncestralDiscrete, best for SD1.5 anime)")
    ap.add_argument("--cache-dir", default=os.path.join(here, "cache"),
                    help="OpenVINO GPU kernel cache directory ('' disables)")
    args = ap.parse_args()

    if not os.path.isdir(args.model_dir):
        print(f"[OV][ERROR] model directory not found: {args.model_dir}", flush=True)
        return 2

    for _attr in ("width", "height"):
        _v = getattr(args, _attr)
        if _v <= 0:
            _v = 512
        if _v % 8:
            _nv = max(64, (_v // 8) * 8)
            print(f"[OV][WARN] {_attr}={_v} 不是 8 的倍数，已调整为 {_nv}", flush=True)
            _v = _nv
        setattr(args, _attr, _v)

    try:
        import openvino_genai as ov_genai
    except Exception as exc:  # noqa: BLE001
        print(f"[OV][ERROR] failed to import openvino_genai: {exc}", flush=True)
        return 3

    prompt, lora_tags = parse_lora_tags(args.prompt)
    if not prompt:
        prompt = "a red apple on a wooden table, soft daylight, photograph"

    adapter_cfg = None
    if lora_tags:
        adapter_cfg = build_adapter_config(lora_tags, args.lora_model_dir, ov_genai)

    kwargs = {}
    if args.cache_dir:
        try:
            os.makedirs(args.cache_dir, exist_ok=True)
            kwargs["CACHE_DIR"] = args.cache_dir
        except OSError:
            pass
    if adapter_cfg is not None:
        kwargs["adapters"] = adapter_cfg

    print(f"[OV] model  : {os.path.basename(os.path.normpath(args.model_dir))}", flush=True)
    print(f"[OV] device : {args.device}", flush=True)
    t0 = time.time()
    try:
        with _quiet_stderr(adapter_cfg is not None):
            pipe = ov_genai.Text2ImagePipeline(args.model_dir, args.device, **kwargs)
    except Exception as exc:  # noqa: BLE001
        print(f"[OV][ERROR] failed to load pipeline on {args.device}: {exc}", flush=True)
        return 4
    print(f"[OV] loaded in {time.time() - t0:.2f}s", flush=True)

    if args.scheduler != "default":
        sched_types = {
            "euler_a": "EULER_ANCESTRAL_DISCRETE",
            "euler": "EULER_DISCRETE",
            "ddim": "DDIM",
            "lcm": "LCM",
            "pndm": "PNDM",
        }
        try:
            sched_cfg = os.path.join(args.model_dir, "scheduler", "scheduler_config.json")
            sched_type = getattr(ov_genai.Scheduler.Type, sched_types[args.scheduler])
            pipe.set_scheduler(ov_genai.Scheduler.from_config(sched_cfg, sched_type))
            print(f"[OV] scheduler: {sched_types[args.scheduler]}", flush=True)
        except Exception as exc:  # noqa: BLE001
            print(f"[OV][WARN] failed to set scheduler '{args.scheduler}', using model default: {exc}", flush=True)

    count = max(1, args.count)
    base_seed = args.seed
    rng = random.SystemRandom()
    for i in range(count):
        if base_seed is None or base_seed < 0:
            seed = rng.randint(0, 2 ** 31 - 1)
        else:
            seed = base_seed + i
        t0 = time.time()
        image = pipe.generate(
            prompt,
            negative_prompt=args.negative,
            num_inference_steps=args.steps,
            guidance_scale=args.cfg,
            width=args.width,
            height=args.height,
            rng_seed=seed,
        )
        dt = time.time() - t0
        out_path = output_path_for(args.output, i, count)
        save_image(image.data, out_path)
        print(f"[OV] [{i + 1}/{count}] {args.width}x{args.height} steps={args.steps} seed={seed} "
              f"{dt:.2f}s -> {out_path}", flush=True)

    try:
        m = pipe.get_performance_metrics()
        print(f"[OV] generate_duration(last)={m.get_generate_duration() / 1000.0:.2f}s", flush=True)
    except Exception:  # noqa: BLE001
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
