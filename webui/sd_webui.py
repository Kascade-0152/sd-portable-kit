"""sd.cpp WebUI — 轻量网页出图服务 (OpenVINO GPU, 文生图/图生图/局部重绘).

纯新增组件：不修改 sd_launch.bat / ov_generate.py 的任何行为。
复用 openvino\\venv、models_ov 模型、loras 目录与 openvino\\cache 内核缓存，
并直接 import ov_generate.py 里的 LoRA / 存图工具函数。

启动:  ..\\openvino\\venv\\Scripts\\python.exe sd_webui.py [--port 8765]
       (或直接双击 启动网页版UI.bat)
输出:  ..\\output\\webui\\webui_时间戳_s种子.png
"""

import argparse
import base64
import io
import json
import os
import random
import sys
import threading
import time
import urllib.parse
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)                       # project root

sys.path.insert(0, os.path.join(ROOT, "openvino"))
import ov_generate  # noqa: E402  复用现有 CLI 脚本的 LoRA 解析 / Adapter / 存图

import numpy as np                    # noqa: E402
import openvino as ov                 # noqa: E402
import openvino_genai as ov_genai     # noqa: E402
from PIL import Image, ImageFilter    # noqa: E402

MODELS_DIR = os.path.join(ROOT, "models_ov")
LORA_DIR = os.path.join(ROOT, "loras")
OUT_DIR = os.path.join(ROOT, "output", "webui")
PROMPTS_FILE = os.path.join(HERE, "prompts.json")
CACHE_DIR = os.path.join(ROOT, "openvino", "cache")
DEVICE = "GPU"
SCHED_TYPES = {"euler_a": "EULER_ANCESTRAL_DISCRETE", "euler": "EULER_DISCRETE",
               "ddim": "DDIM", "lcm": "LCM", "pndm": "PNDM"}
SCHEDULER = "euler_a"                # 与 ov_generate.py 默认一致 (PNDM 会崩脸)

GEN_LOCK = threading.Lock()          # 单 GPU：加载+生成全部串行
FILE_LOCK = threading.Lock()
_PIPES = {}                          # (kind, model, lora_sig) -> pipeline
_PIPE_MAX = 4
_MASK_CH = [1]                       # 蒙版张量通道数: 1, 失败自动尝试 3


def log(*a):
    print("[webui]", *a, flush=True)


# ---------------------------------------------------------------- 资源列表

def list_models():
    if not os.path.isdir(MODELS_DIR):
        return []
    return sorted(d for d in os.listdir(MODELS_DIR)
                  if os.path.isdir(os.path.join(MODELS_DIR, d)))


def _lora_family(path):
    """SDXL LoRA (dual text encoder keys / suffix) -> 'sdxl', otherwise 'sd15'."""
    try:
        with open(path, "rb") as f:
            raw = f.read(8)
            if len(raw) < 8:
                return "sd15"
            hlen = int.from_bytes(raw, "little")
            if not (0 < hlen < 50_000_000):
                return "sd15"
            chunk = f.read(min(hlen, 65536)).decode("utf-8", "ignore")
        if any(k in chunk for k in ("lora_te2_", "lora_te1_", "text_encoder_2", "label_emb")):
            return "sdxl"
    except OSError:
        pass
    base = os.path.basename(path).lower()
    if (base.endswith("_animagine_xl4.safetensors") or base.endswith("_wai_illustrious_v17.safetensors")
            or base.startswith("sdxl")):
        return "sdxl"
    return "sd15"


def _is_sdxl_model(model_dir):
    fam = _model_family(model_dir)
    return ("StableDiffusionXL" in fam) or ("SDXL" in fam.upper())


def list_loras(model=None):
    want_sdxl = _is_sdxl_model(os.path.join(MODELS_DIR, model)) if model else False
    out = []
    if os.path.isdir(LORA_DIR):
        for fn in sorted(os.listdir(LORA_DIR)):
            if fn.lower().endswith((".safetensors", ".ckpt")):
                p = os.path.join(LORA_DIR, fn)
                if (_lora_family(p) == "sdxl") != want_sdxl:
                    continue
                name = os.path.splitext(fn)[0]
                trig = ""
                tp = os.path.join(LORA_DIR, name + ".txt")
                if os.path.isfile(tp):
                    try:
                        with open(tp, encoding="utf-8") as f:
                            trig = f.read().strip()
                    except OSError:
                        pass
                out.append({"name": name, "trigger": trig})
    return out


def gallery():
    os.makedirs(OUT_DIR, exist_ok=True)
    fs = [f for f in os.listdir(OUT_DIR) if f.lower().endswith(".png")]
    fs.sort(key=lambda f: os.path.getmtime(os.path.join(OUT_DIR, f)), reverse=True)
    return fs[:80]


# ---------------------------------------------------------------- 提示词库

def load_prompts():
    with FILE_LOCK:
        try:
            with open(PROMPTS_FILE, encoding="utf-8") as f:
                items = json.load(f)
                return items if isinstance(items, list) else []
        except (OSError, ValueError):
            return []


def _write_prompts(items):
    with FILE_LOCK, open(PROMPTS_FILE, "w", encoding="utf-8") as f:
        json.dump(items, f, ensure_ascii=False, indent=1)


def save_prompt(entry):
    name = str(entry.get("name") or "").strip()
    if not name:
        raise ValueError("缺少名称")
    items = [x for x in load_prompts() if x.get("name") != name]
    items.append({"name": name, "ts": int(time.time()), "settings": entry.get("settings") or {}})
    _write_prompts(items)
    return items


def delete_prompt(name):
    items = [x for x in load_prompts() if x.get("name") != name]
    _write_prompts(items)
    return items


# ---------------------------------------------------------------- 管线管理

def _build_adapters(loras):
    cfg = None
    for name, weight in loras:
        path = ov_generate.find_lora(LORA_DIR, name)
        if not path:
            log(f"LoRA not found: {name}")
            continue
        try:
            ad = ov_genai.Adapter(path)
        except Exception as exc:  # noqa: BLE001
            log(f"LoRA load failed {name}: {exc}")
            continue
        if cfg is None:
            cfg = ov_genai.AdapterConfig(ov_genai.AdapterConfig.Mode.MODE_STATIC)
        cfg = cfg.add(ad, float(weight))
        log(f"LoRA + {name} w={weight}")
    return cfg


def _model_family(model_dir):
    try:
        with open(os.path.join(model_dir, "model_index.json"), encoding="utf-8") as f:
            return str(json.load(f).get("_class_name", ""))
    except (OSError, ValueError):
        return ""


def _set_scheduler(pipe, model_dir):
    fam = _model_family(model_dir)
    # flow-matching 系 (FLUX / Qwen-Image / SD3 / Sana) 必须用自带 FlowMatch 调度器,
    # 不能套用 SD1.5 的 euler_a 修正 (PNDM 崩脸只针对 SD1.x/SDXL)
    if any(k in fam for k in ("Flux", "Qwen", "SD3", "StableDiffusion3", "Sana")):
        log(f"scheduler: model default (flow-matching, family={fam})")
        return
    try:
        cfg = os.path.join(model_dir, "scheduler", "scheduler_config.json")
        st = getattr(ov_genai.Scheduler.Type, SCHED_TYPES[SCHEDULER])
        pipe.set_scheduler(ov_genai.Scheduler.from_config(cfg, st))
    except Exception as exc:  # noqa: BLE001
        log("scheduler fallback to model default:", exc)


def get_pipe(kind, model, loras):
    """kind: txt2img | img2img | inpaint。调用方必须持有 GEN_LOCK。"""
    model_dir = os.path.join(MODELS_DIR, model)
    sig = tuple(sorted({(str(n), float(w)) for n, w in loras}))
    key = (kind, model, sig)
    pipe = _PIPES.get(key)
    if pipe is not None:
        return pipe
    while len(_PIPES) >= _PIPE_MAX:
        _PIPES.pop(next(iter(_PIPES)))
    cls = {"txt2img": ov_genai.Text2ImagePipeline,
           "img2img": ov_genai.Image2ImagePipeline,
           "inpaint": ov_genai.InpaintingPipeline}[kind]
    kwargs = {}
    try:
        os.makedirs(CACHE_DIR, exist_ok=True)
        kwargs["CACHE_DIR"] = CACHE_DIR
    except OSError:
        pass
    ad = _build_adapters(sig)
    if ad is not None:
        kwargs["adapters"] = ad
    t0 = time.time()
    with ov_generate._quiet_stderr(ad is not None):
        try:
            pipe = cls(model_dir, DEVICE, **kwargs)
        except Exception:
            if "CACHE_DIR" in kwargs:      # 极端情况下缓存属性不被接受 → 去掉重试
                kwargs.pop("CACHE_DIR")
                pipe = cls(model_dir, DEVICE, **kwargs)
            else:
                raise
    _set_scheduler(pipe, model_dir)
    log(f"{kind} pipeline [{model}] loaded in {time.time() - t0:.1f}s")
    _PIPES[key] = pipe
    return pipe


# ---------------------------------------------------------------- 图像转换

def b64_to_pil(s, mode="RGB"):
    if not s:
        raise ValueError("缺少图像数据")
    s = str(s)
    if s.startswith("data:") and "," in s:
        s = s.split(",", 1)[1]
    return Image.open(io.BytesIO(base64.b64decode(s))).convert(mode)


def img_tensor(img):
    return ov.Tensor(np.ascontiguousarray(np.asarray(img.convert("RGB"), np.uint8)[None, ...]))


def mask_tensor_1ch(mask):
    a = np.asarray(mask.convert("L"), np.uint8)[None, ..., None]   # (1,H,W,1)
    return ov.Tensor(np.ascontiguousarray(a))


def prep_source(img, max_side=1024):
    w, h = img.size
    if max(w, h) > max_side:
        k = max_side / max(w, h)
        img = img.resize((max(64, int(w * k)), max(64, int(h * k))), Image.LANCZOS)
        w, h = img.size
    w8, h8 = max(64, (w // 8) * 8), max(64, (h // 8) * 8)
    if (w8, h8) != (w, h):
        img = img.resize((w8, h8), Image.LANCZOS)
    return img


def res_to_pil(res):
    arr = np.asarray(res.data)
    if arr.ndim == 4:
        arr = arr[0]
    if arr.ndim == 3 and arr.shape[0] in (1, 3) and arr.shape[2] not in (1, 3):
        arr = np.transpose(arr, (1, 2, 0))
    if arr.dtype != np.uint8:
        if arr.size and float(arr.max()) <= 1.0 + 1e-3:
            arr = arr * 255.0
        arr = np.clip(arr, 0, 255).astype(np.uint8)
    return Image.fromarray(arr)


def round8(v, lo=256, hi=1024):
    v = max(lo, min(hi, int(v)))
    return max(64, (v // 8) * 8)


# ---------------------------------------------------------------- 生成

def do_generate(p):
    mode = p.get("mode") or "txt2img"
    if mode not in ("txt2img", "img2img", "inpaint"):
        raise ValueError(f"未知模式 {mode!r}")
    models = list_models()
    model = p.get("model") or (models[0] if models else None)
    if model not in models:
        raise ValueError(f"未知模型 {model!r}")

    prompt, tags = ov_generate.parse_lora_tags(str(p.get("prompt") or ""))
    if not prompt.strip():
        raise ValueError("提示词为空")
    negative = str(p.get("negative") or "")

    loras, seen = [], set()
    for n, w in list(tags) + [(l.get("name"), l.get("weight", 1.0)) for l in (p.get("loras") or [])]:
        n = str(n).strip()
        if not n or n in seen:
            continue
        seen.add(n)
        try:
            w = float(w)
        except (TypeError, ValueError):
            w = 1.0
        loras.append((n, min(max(w, 0.0), 2.0)))

    model_is_sdxl = _is_sdxl_model(os.path.join(MODELS_DIR, model))
    for n, _w in loras:
        p = ov_generate.find_lora(LORA_DIR, n)
        if p and (_lora_family(p) == "sdxl") != model_is_sdxl:
            raise ValueError(f"LoRA {n} 与当前模型不匹配（SDXL 与 SD1.5 的 LoRA 不能混用）")

    steps = max(1, min(60, int(p.get("steps", 20))))
    cfg = max(1.0, min(20.0, float(p.get("cfg", 7.0))))
    seed = int(p.get("seed", -1))
    count = max(1, min(4, int(p.get("count", 1))))
    strength = max(0.05, min(1.0, float(p.get("strength", 0.55))))

    src = mask = None
    if mode != "txt2img":
        src = prep_source(b64_to_pil(p.get("image")))
    if mode == "inpaint":
        mask = b64_to_pil(p.get("mask"), "L").resize(src.size)
        if np.asarray(mask).max() == 0:
            raise ValueError("蒙版是空的（白色区域=重绘区域）")

    rng = random.SystemRandom()
    files, seeds, blend = [], [], False
    t_start = time.time()
    with GEN_LOCK:
        pipe = get_pipe(mode, model, loras)
        for i in range(count):
            s = rng.randint(0, 2 ** 31 - 1) if seed < 0 else seed + i
            kw = dict(negative_prompt=negative, num_inference_steps=steps,
                      guidance_scale=cfg, rng_seed=s)
            t0 = time.time()
            if mode == "txt2img":
                w, h = round8(p.get("width", 512)), round8(p.get("height", 512))
                res = pipe.generate(prompt, width=w, height=h, **kw)
            elif mode == "img2img":
                res = pipe.generate(prompt, image=img_tensor(src), strength=strength, **kw)
            else:
                try:
                    if _MASK_CH[0] == 1:
                        mt = mask_tensor_1ch(mask)
                    else:
                        mt = img_tensor(mask.convert("RGB"))
                    res = pipe.generate(prompt, image=img_tensor(src), mask_image=mt, **kw)
                except Exception as exc:  # noqa: BLE001
                    msg = str(exc).lower()
                    if _MASK_CH[0] == 1 and any(k in msg for k in ("shape", "channel", "mask", "size")):
                        _MASK_CH[0] = 3       # 该版本要求 3 通道蒙版 → 记住并重试
                        log("mask 1ch rejected, retry with 3ch")
                        res = pipe.generate(prompt, image=img_tensor(src),
                                            mask_image=img_tensor(mask.convert("RGB")), **kw)
                    else:
                        raise
            dt = time.time() - t0
            fname = (time.strftime("webui_%Y%m%d_%H%M%S")
                     + (f"_{i}" if count > 1 else "") + f"_s{s}.png")
            ov_generate.save_image(res.data, os.path.join(OUT_DIR, fname))
            files.append(fname)
            seeds.append(s)
            log(f"{mode} {fname} seed={s} {dt:.1f}s")
    return {"ok": True, "files": files, "seeds": seeds, "blend": blend,
            "time_s": round(time.time() - t_start, 1), "model": model, "mode": mode}


def do_generate_blend_fallback(p, err):
    """原生 InpaintingPipeline 彻底不可用时：img2img 全图重绘 + 蒙版羽化贴回。"""
    log(f"inpaint fallback to blend (native failed: {err})")
    src = prep_source(b64_to_pil(p.get("image")))
    mask = b64_to_pil(p.get("mask"), "L").resize(src.size)
    prompt, tags = ov_generate.parse_lora_tags(str(p.get("prompt") or ""))
    loras = [(str(n), float(w or 1.0)) for n, w in tags]
    for l in (p.get("loras") or []):
        loras.append((str(l.get("name")), float(l.get("weight", 1.0))))
    model = p.get("model")
    steps = max(1, min(60, int(p.get("steps", 20))))
    cfg = max(1.0, min(20.0, float(p.get("cfg", 7.0))))
    strength = max(0.4, min(1.0, float(p.get("strength", 0.75))))
    s = int(p.get("seed", -1))
    s = random.SystemRandom().randint(0, 2 ** 31 - 1) if s < 0 else s
    with GEN_LOCK:
        pipe = get_pipe("img2img", model, loras)
        res = pipe.generate(prompt, image=img_tensor(src), strength=strength,
                            negative_prompt=str(p.get("negative") or ""),
                            num_inference_steps=steps, guidance_scale=cfg, rng_seed=s)
        out = Image.composite(res_to_pil(res).resize(src.size), src,
                              mask.filter(ImageFilter.GaussianBlur(4)))
        fname = time.strftime("webui_%Y%m%d_%H%M%S") + f"_blend_s{s}.png"
        os.makedirs(OUT_DIR, exist_ok=True)
        out.save(os.path.join(OUT_DIR, fname))
    return {"ok": True, "files": [fname], "seeds": [s], "blend": True,
            "time_s": 0.0, "model": model, "mode": "inpaint"}


# ---------------------------------------------------------------- HTTP

class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "sdcpp-webui/1.0"

    def log_message(self, *a):
        pass

    def _send_body(self, code, body, ctype):
        try:
            self.send_response(code)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass

    def _json(self, obj, code=200):
        self._send_body(code, json.dumps(obj, ensure_ascii=False).encode("utf-8"),
                        "application/json; charset=utf-8")

    def _file(self, path, ctype):
        try:
            with open(path, "rb") as f:
                body = f.read()
        except OSError:
            return self._json({"ok": False, "error": "not found"}, 404)
        self._send_body(200, body, ctype)

    # -- GET ----------------------------------------------------------
    def do_GET(self):
        u = urllib.parse.urlparse(self.path)
        path = u.path
        try:
            if path in ("/", "/index.html"):
                return self._file(os.path.join(HERE, "index.html"), "text/html; charset=utf-8")
            if path == "/api/models":
                return self._json(list_models())
            if path == "/api/loras":
                q = urllib.parse.parse_qs(u.query)
                return self._json(list_loras((q.get("model") or [None])[0]))
            if path == "/api/prompts":
                return self._json(load_prompts())
            if path == "/api/gallery":
                return self._json(gallery())
            if path.startswith("/output/"):
                name = os.path.basename(urllib.parse.unquote(path))
                if name.lower().endswith(".png"):
                    return self._file(os.path.join(OUT_DIR, name), "image/png")
            return self._json({"ok": False, "error": "not found"}, 404)
        except Exception as exc:  # noqa: BLE001
            log("GET error:", repr(exc))
            return self._json({"ok": False, "error": str(exc)}, 500)

    # -- POST ---------------------------------------------------------
    def do_POST(self):
        u = urllib.parse.urlparse(self.path)
        try:
            n = int(self.headers.get("Content-Length", 0))
            p = json.loads(self.rfile.read(n) or b"{}")
        except (ValueError, OSError) as exc:
            return self._json({"ok": False, "error": f"bad request: {exc}"}, 400)
        try:
            if u.path == "/api/generate":
                try:
                    return self._json(do_generate(p))
                except Exception as exc:  # noqa: BLE001
                    if p.get("mode") == "inpaint":
                        try:
                            return self._json(do_generate_blend_fallback(p, exc))
                        except Exception as exc2:  # noqa: BLE001
                            log("blend fallback failed:", repr(exc2))
                            return self._json({"ok": False, "error": f"{exc} / fallback: {exc2}"}, 400)
                    log("generate error:", repr(exc))
                    return self._json({"ok": False, "error": str(exc)}, 400)
            if u.path == "/api/prompts":
                return self._json(save_prompt(p))
            return self._json({"ok": False, "error": "not found"}, 404)
        except Exception as exc:  # noqa: BLE001
            log("POST error:", repr(exc))
            return self._json({"ok": False, "error": str(exc)}, 500)

    # -- DELETE -------------------------------------------------------
    def do_DELETE(self):
        u = urllib.parse.urlparse(self.path)
        if u.path == "/api/prompts":
            name = urllib.parse.parse_qs(u.query).get("name", [""])[0]
            return self._json(delete_prompt(name))
        return self._json({"ok": False, "error": "not found"}, 404)


def main():
    ap = argparse.ArgumentParser(description="sd.cpp WebUI server (OpenVINO GPU)")
    ap.add_argument("--port", type=int, default=8765)
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--no-browser", action="store_true")
    a = ap.parse_args()

    os.makedirs(OUT_DIR, exist_ok=True)
    models = list_models()
    url = f"http://{a.host}:{a.port}/"
    try:
        srv = ThreadingHTTPServer((a.host, a.port), Handler)
    except OSError as exc:
        print(f"[webui][ERROR] 端口 {a.port} 无法监听 ({exc})；"
              f"可能已有一个 WebUI 在跑 → 直接打开 {url}，或换端口 --port 88xx", flush=True)
        return 1
    srv.daemon_threads = True

    log(f"models : {models}")
    log(f"loras  : {len(list_loras())} 个")
    log(f"output : {OUT_DIR}")
    log(f"URL    : {url}  (Ctrl+C 退出)")
    if not a.no_browser:
        threading.Timer(1.2, lambda: webbrowser.open(url)).start()
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        log("bye")
    return 0


if __name__ == "__main__":
    sys.exit(main())
