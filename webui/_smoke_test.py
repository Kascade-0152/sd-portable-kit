# WebUI 冒烟测试: 先启动 sd_webui.py, 再运行本脚本
# ..\openvino\venv\Scripts\python.exe _smoke_test.py [port]
import base64, io, json, sys, time, urllib.request
from PIL import Image, ImageDraw

PORT = sys.argv[1] if len(sys.argv) > 1 else "8765"
B = f"http://127.0.0.1:{PORT}"
MODEL = None  # set below from the server list (or pass model name as 2nd arg)

def get(path):
    return json.loads(urllib.request.urlopen(B + path, timeout=60).read())

def post(path, obj, method="POST"):
    data = json.dumps(obj).encode() if obj is not None else b"{}"
    r = urllib.request.Request(B + path, data,
                               {"Content-Type": "application/json"}, method=method)
    try:
        return json.loads(urllib.request.urlopen(r, timeout=900).read())
    except urllib.error.HTTPError as e:      # 4xx/5xx 也带 JSON 错误体
        return json.loads(e.read())

def gen(payload):
    t0 = time.time()
    j = post("/api/generate", payload)
    dt = time.time() - t0
    print(f"  -> ok={j.get('ok')} files={j.get('files')} blend={j.get('blend')} "
          f"seeds={j.get('seeds')} server={j.get('time_s')}s wall={dt:.1f}s")
    if not j.get("ok"):
        print("  ERROR:", j.get("error"))
    return j

print("models:", get("/api/models"))
MODEL = sys.argv[2] if len(sys.argv) > 2 else ((get("/api/models") or ["mistoonAnime_v10_fp16"])[0])
print("loras :", len(get("/api/loras")))

print("[1] txt2img 512x512 x8步")
j = gen({"mode": "txt2img", "model": MODEL, "prompt": "1girl, smile, cherry blossoms, high quality",
         "steps": 8, "width": 512, "height": 512, "seed": 42})
f0 = j["files"][0]
buf = base64.b64encode(urllib.request.urlopen(B + "/output/" + f0, timeout=60).read()).decode()
data = "data:image/png;base64," + buf

print("[2] img2img strength=0.5")
j = gen({"mode": "img2img", "model": MODEL, "prompt": "1girl, red dress, night city",
         "image": data, "strength": 0.5, "steps": 8, "seed": 7})
f1 = j["files"][0]

print("[3] inpaint 中央白方块蒙版")
m = Image.new("L", (512, 512), 0)
d = ImageDraw.Draw(m)
d.rectangle([190, 140, 330, 290], fill=255)
mb = io.BytesIO(); m.save(mb, "PNG")
j = gen({"mode": "inpaint", "model": MODEL, "prompt": "a small white cat sitting",
         "image": data, "mask": "data:image/png;base64," + base64.b64encode(mb.getvalue()).decode(),
         "strength": 0.75, "steps": 8, "seed": 11})
f2 = j["files"][0]

print("[4] txt2img + LoRA example_lora")
j = gen({"mode": "txt2img", "model": MODEL, "prompt": "example_lora, standing, school uniform",
         "loras": [{"name": "example_lora", "weight": 0.9}], "steps": 8, "seed": 99})

print("[5] 提示词库 save/list/delete")
post("/api/prompts", {"name": "_smoke", "settings": {"prompt": "x"}})
names = [p["name"] for p in get("/api/prompts")]
print("  names:", names)
post("/api/prompts?name=_smoke", None, "DELETE")
names2 = [p["name"] for p in get("/api/prompts")]
print("  after delete:", names2, "OK" if "_smoke" not in names2 else "FAIL")

print("[6] 错误处理: 空提示词")
j = post("/api/generate", {"mode": "txt2img", "model": MODEL, "prompt": ""})
print("  expect ok=False:", j)

print()
print("结果文件:", f0, f1, f2)
print("SMOKE DONE")