# SD Portable Kit — Intel Arc 文生图便携包 / Portable Text-to-Image Kit for Intel Arc

**OpenVINO GPU · Vulkan GPU · CPU 三后端（Windows）+ macOS / Apple Silicon（Metal GPU · CPU）/ Three backends on Windows + Metal/CPU on Apple Silicon**

一套 Windows 下开箱即用的文生图工作流：主引擎 OpenVINO GenAI（Intel Arc 核显 XMX），回退引擎 stable-diffusion.cpp（Vulkan / CPU），中文交互启动器 + 网页版 UI + 模型自动下载脚本。
A ready-to-run Windows text-to-image toolkit: OpenVINO GenAI as the primary engine (Intel Arc iGPU XMX), stable-diffusion.cpp (Vulkan / CPU) as fallback, with an interactive launcher, a local WebUI and a model downloader.

> ⚠️ 发行包（v1.0）**不含模型权重**，用 `download_models.ps1` 一键下载或自行放入 `models\`。
> ⚠️ Release v1.0 ships **without model weights** — use `download_models.ps1` or place your own checkpoints in `models\`.

## 目录结构 / Repository Layout

```
sd-portable-kit/
├─ sd_launch.bat            主启动器（交互菜单 + 命令行；OpenVINO/Vulkan/CPU 三后端）
│                           Main launcher: interactive menu + CLI, three backends
├─ sd_launch_legacy.bat     原版启动器备份（只用 sd-cli.exe） / legacy launcher (sd-cli only)
├─ apply_lora.ps1           LoRA 激发词自动注入 / LoRA trigger-word injection
├─ list_lora.ps1            LoRA 扫描 + 索引（-Family sd15|sdxl|all）
├─ download_models.ps1      自动下载模型（断点续传 + 字节数校验） / model downloader
├─ setup_openvino_env.ps1   一键创建两个 Python 环境（需 uv） / create runtime + convert venvs
├─ openvino/
│  ├─ ov_generate.py        OpenVINO GenAI 生图脚本（GPU=Arc XMX；支持 LoRA Adapter）
│  └─ tools/
│     ├─ convert_model.ps1  单文件 SD1.5 → OpenVINO FP16（约 1 分钟，纯 CPU）
│     ├─ convert_to_diffusers.py
│     └─ sd15-diffusers-config/   （离线转换用 diffusers 配置）
├─ webui/                   sd_webui.py + index.html + 启动网页版UI.bat（127.0.0.1:8765）
├─ macos/                   Apple Silicon（M1–M6）用：get_sdcpp_macos.sh（下载官方 macOS arm64 Metal 包）+ sd_launch_mac.sh（Metal / CPU 启动器）
└─ models/  models_ov/  loras/  output/  openvino/cache/   （空文件夹骨架，内含放置说明）
```

发行包（Release zip）额外包含 / The release zip additionally contains:
`sd-cli.exe`、`sd-server.exe`、`stable-diffusion.dll`、`ggml*.dll`（含 `ggml-vulkan.dll` 与各 CPU 变体）、`webm.dll`、`libwebp*.dll`、`libsharpyuv.dll`、`LICENSES/`（sd.cpp MIT、ggml MIT 原文）。

## 三种运行模式 / Three Backends

| 模式 Mode | 引擎 Engine | 设备 Device | 适用模型 Models | 实测 Speed (本机 tested) |
|---|---|---|---|---|
| **[1] OpenVINO GPU** | OpenVINO GenAI 2026.5.1 | Intel Arc iGPU (XMX)；`--device CPU` 可纯 CPU | SD1.5（+ 可选 Z-Image-Turbo） | 512² 20步 **2.3 s** |
| **[2] Legacy Vulkan** | stable-diffusion.cpp | GPU (Vulkan) | SD1.5 + SDXL | 512² 10步 11.2 s；SDXL 1024² 28步 119.2 s |
| **[3] Legacy CPU** | stable-diffusion.cpp | CPU | SD1.5 + SDXL | 最慢，仅回退 / slow fallback（≈20 s/步） |

## macOS / Apple Silicon（M6 等 M 系列）— Metal GPU / CPU

> Apple 芯片上 **OpenVINO 不可用**（Intel 专有），也不需要 Vulkan：stable-diffusion.cpp 上游原生支持 **Metal**，官方每个 release 都带 macOS arm64 二进制（已核查：其 `libstable-diffusion.dylib` 含 `ggml_metal_*`、`MTLCreateSystemDefaultDevice`、`newLibraryWithSource` 等 Metal 后端符号，Metal 内核运行时针对当前 GPU 编译 → M6 的 12 核 GPU 自动生效）。
> On Apple Silicon, OpenVINO is unavailable (Intel-only) and Vulkan is not needed: upstream stable-diffusion.cpp ships a native **Metal** build for macOS arm64 in every release.

```bash
bash macos/get_sdcpp_macos.sh          # 下载官方 macOS arm64 包（Metal）→ bin/mac/
# 把模型放进 models/（SD1.5 / SDXL 单文件 .safetensors 或 .gguf）
bash macos/sd_launch_mac.sh            # 交互菜单：选模型 → [1] Metal GPU / [2] CPU → 提示词/尺寸/步数
bash macos/sd_launch_mac.sh animagine-xl-4.0-opt.safetensors metal "1girl, smile" 1024 1024 28 42 1
```
- 两种模式 / Two modes：**[1] Metal GPU**（Apple GPU，推荐）· **[2] CPU**（回退）
- 可选环境变量：`SD_EXTRA_ARGS="--diffusion-fa"`（追加 sd.cpp 参数，如 flash attention）、`SD_NO_VAE_TILING=1`、`SD_NO_OPEN=1`
- 自行编译 / Build from source：`xcode-select --install && cmake -B build -DSD_METAL=ON && cmake --build build --config Release`
- LoRA：放到 `loras/`，提示词里写 `<lora:名字:0.8>`（自动加 `--lora-model-dir loras`）；SDXL 若放了 `models/sdxl_vae-fp16-fix.safetensors` 会自动带 `--vae`

**M6 建议 / Tips for Apple M6**
- M6：12 核 GPU（每核带 Neural Accelerator）、最高 32GB 统一内存（170 GB/s；16GB 版 153 GB/s）——Metal 后端直接使用 GPU 与统一内存
- 16GB 版：优先 SD1.5 或 GGUF 量化权重（q8_0 / q4_k），保留默认 `--vae-tiling`，可试 `SD_EXTRA_ARGS="--diffusion-fa"`
- 24GB / 32GB 版：SDXL fp16 1024×1024 28 步没有压力
- 上游 `docs/build.md` 提醒 Metal 在超大矩阵上仍有效能问题，超大模型（FLUX / Qwen-Image 等）在 Mac 上可能不如 SD1.5 / SDXL / Z-Image 顺
- ⚠️ 作者本机是 Windows + Intel Arc，macOS 脚本与上述建议 **未在真机实测** / not tested on a real Mac by the author

## 准备 / Setup

### 1. 基础环境 / Requirements
- Windows 10/11 x64，8 GB+ 内存，Python 3.12（[uv](https://docs.astral.sh/uv/) 管理）
- Intel Arc 核显 + 较新驱动（OpenVINO GPU 插件）；无 Intel GPU 时 OpenVINO 可用 `--device CPU`
- Intel Arc iGPU with a recent driver; without an Intel GPU, OpenVINO still works via `--device CPU`

### 2. sd.cpp 二进制 / sd.cpp binaries
发行包已自带。仓库源码用法：从 [stable-diffusion.cpp releases](https://github.com/leejet/stable-diffusion.cpp/releases) 下载 Windows 版，把 `sd-cli.exe`、`sd-server.exe`、`stable-diffusion.dll`、`ggml*.dll`、`webm.dll`、`libwebp*.dll` 放到根目录（本项目在 upstream commit `d637cfb` 的构建上验证）。
Included in the release zip. From source: grab the Windows build from the official releases and put the exe/dll files in the repo root (tested with commit `d637cfb`).

### 3. Python 环境 / Python environments
```powershell
powershell -NoProfile -File setup_openvino_env.ps1
```
创建 / creates `openvino\venv\`（openvino / openvino-genai / openvino-tokenizers 2026.5.1 + pillow + numpy）与 `openvino\tools\convert-venv\`（optimum-intel 2.4.1 + diffusers/transformers/torch）。

### 4. 模型 / Models
自动下载（保存到 `models\`；`-Mirror https://hf-mirror.com` 国内镜像、`-Proxy http://127.0.0.1:7897` 走代理）：
```powershell
powershell -NoProfile -File download_models.ps1                          # 全部（SD1.5 + SDXL + VAE）
powershell -NoProfile -File download_models.ps1 -Set sd15 -ConvertSd15   # SD1.5 并转 OpenVINO（需先跑 setup_openvino_env.ps1）
powershell -NoProfile -File download_models.ps1 -Set sdxl                # 只下 SDXL 套装
powershell -NoProfile -File download_models.ps1 -Set list                # 查看清单
```
| 文件 File | 模型 Model | 来源 Source | 大小 Size |
|---|---|---|---|
| `7th_anime_v3_B_fp16.safetensors` | SD1.5 | `mixfox/7th_anime_v3_fp16`（社区转存，原 Civitai） | 1.99 GB |
| `mistoonAnime_v10.safetensors` | SD1.5 | `nergaldarski/mistoonAnime`（社区转存，原 Civitai） | 1.99 GB |
| `animagine-xl-4.0-opt.safetensors` | SDXL | `cagliostrolab/animagine-xl-4.0`（官方，OpenRAIL++） | 6.46 GB |
| `waiIllustriousSDXL_v170.safetensors` | SDXL | `LyliaEngine/waiIllustriousSDXL_v170`（官方，CDLA-Permissive-2.0） | 6.46 GB |
| `sdxl_vae-fp16-fix.safetensors` | VAE | `madebyollin/sdxl-vae-fp16-fix`（官方） | 0.31 GB |

或者手动 / Manual：
- 单文件 checkpoint 放 `models\`；转 OpenVINO（约 1 分钟，纯 CPU）：
  ```powershell
  powershell -NoProfile -File openvino\tools\convert_model.ps1 -ModelPath "models\my_model.safetensors" -Name my_model -WeightFormat fp16
  ```
  产物在 `models_ov\my_model_fp16\`（fp16 / int8 / int4 / fp32；Arc XMX 上 fp16≈int8 速度，推荐 fp16）
- LoRA 放 `loras\`（diffusers 格式）；同名 `.txt` 写激发词（英文逗号分隔，自动注入提示词）
- 模型许可以各自原仓库为准 / each model keeps its own license

## 使用 / Usage

### 交互菜单 / Interactive menu
双击 `sd_launch.bat`：选模型 → 选 Backend（[1] OpenVINO GPU / [2] Legacy Vulkan / [3] Legacy CPU）→ 提示词 → 尺寸/步数/种子/张数 → LoRA 多选（自动激发词）。
Double-click `sd_launch.bat`: pick model → backend → prompt → size/steps/seed/count → LoRA(s).

### 命令行 / Command line
```powershell
sd_launch.bat 7 gpu "prompt here" 512 512 20 -1 1
rem  MODEL | BACKEND(gpu=OpenVINO / vulkan / cpu) | prompt | W | H | steps | seed(-1 random) | count
rem  命令行模式不自动挂 LoRA / CLI mode does not auto-apply LoRA
```

### ov_generate.py（OpenVINO）
```powershell
openvino\venv\Scripts\python.exe openvino\ov_generate.py ^
  --model-dir models_ov\7th_anime_v3_B_fp16 ^
  --prompt "1girl, smile, cherry blossoms" --negative "lowres, bad anatomy" ^
  --steps 20 --cfg 7 --width 512 --height 512 --seed 42 --count 1 ^
  --output "output\img_%03d.png" --device GPU --lora-model-dir loras
```
`--device GPU|CPU|NPU`；`--scheduler euler_a`（默认）`|euler|ddim|lcm|pndm|default`；提示词里可写 `<lora:名字:权重>`。

### sd-cli.exe（Vulkan / CPU）
```powershell
sd-cli.exe -m models\my_model.safetensors -p "prompt" --steps 20 --cfg-scale 7 ^
  -W 512 -H 512 -s 42 -o output\img.png ^
  --backend vulkan0 --diffusion-fa --diffusion-conv-direct --disable-segmented-compute --eager-load
```
`--backend vulkan0 | cpu`。

### 网页版 UI / WebUI
双击 `webui\启动网页版UI.bat` → 自动打开 `http://127.0.0.1:8765`（只监听本机 / localhost only）：
文生图 / 图生图 / 局部重绘（涂红=重绘区）/ 提示词库 / 图库；LoRA 勾选+权重；模型常驻内存，出图存 `output\webui\`。
Text-to-image / img2img / inpainting (paint mask) / prompt library / gallery; LoRA chips with per-LoRA weight.
冒烟测试 / Smoke test: `openvino\venv\Scripts\python.exe webui\_smoke_test.py [port] [model]`

### Z-Image-Turbo（可选，OpenVINO GenAI 直接调用 / optional, via OpenVINO GenAI）
6B 单流 DiT，8 步蒸馏、无 CFG，原生支持中文与中英文字渲染。OpenVINO 转换版（非官方）：
https://huggingface.co/kascade/z-image-turbo-fp16-ov · [-int8-ov](https://huggingface.co/kascade/z-image-turbo-int8-ov) · [-int4-ov](https://huggingface.co/kascade/z-image-turbo-int4-ov)
```python
import numpy as np
from PIL import Image
import openvino_genai as ov_genai

pipe = ov_genai.Text2ImagePipeline("kascade/z-image-turbo-int4-ov", "GPU")  # 需 openvino-genai >= 2026.5.1
img = pipe.generate("A cute orange tabby cat sitting on a sunlit windowsill, photorealistic",
                    num_inference_steps=8, width=1024, height=1024, guidance_scale=0.0, rng_seed=42)
Image.fromarray(np.array(img.data[0])).save("out.png")   # (H, W, 3) uint8 RGB
```
（Z-Image 还没接进 `sd_launch`/WebUI 菜单，需要手动调或改脚本 / not yet wired into the launcher menus.）

## 性能实测 / Benchmarks

测试机 / Test rig: **Core Ultra 5 338H + Intel Arc B370 iGPU + 32 GB LPDDR5X** · Windows 11 · openvino-genai 2026.5.1 · stable-diffusion.cpp commit `d637cfb`。全部为单张图、GPU 稳态耗时（同进程已预热）；启动首张另加 4–6 s 加载/编译。
Single image, steady-state GPU timings (warm process); add ~4–6 s for the first image after launch.

**SD1.5 — OpenVINO GPU（7th_anime_v3_B_fp16，512×512，cfg 7，euler_a）**

| 步数 Steps | 8 | 12 | 20 | 28 |
|---|---:|---:|---:|---:|
| 生成时间 Time | **1.0 s** | 1.5 s | **2.3 s** | 3.2 s |

768×768 @ 20 步 / steps: 6.7 s

**SD1.5 — Legacy Vulkan（sd.cpp，512×512，含模型加载 / incl. model load）**

| 步数 Steps | 10 | 20 |
|---|---:|---:|
| 生成时间 Time | **11.2 s** | 19.6 s |

首次运行含 Vulkan 管线编译会再慢约 10 s / first run adds ~10 s for pipeline compilation

**SDXL — Legacy Vulkan（sd.cpp，animagine-xl-4.0-opt + fp16-fix VAE，1024×1024，含模型加载 / incl. model load）**

| 步数 Steps | 10 | 28 |
|---|---:|---:|
| 生成时间 Time | **54.5 s** | **119.2 s** |

**SD1.5 — Legacy CPU（sd.cpp，`--backend cpu`，512×512，含加载，仅作回退参考 / fallback reference）**

| 步数 Steps | 4 |
|---|---:|
| 生成时间 Time | 81.5 s（≈20 s/步） |

**Z-Image-Turbo — OpenVINO GPU（1024×1024，8 步，guidance 0.0，省 3 张精度对比）**

| 精度 Variant | fp16 | int8 | int4 |
|---|---:|---:|---:|
| 生成时间 Time | 29.5 s | 20.9 s | **17.7 s** |
| 加载+编译 Load+compile | 38 s | 45 s | 23 s |

结论 / Takeaways:
- SD1.5 上 OpenVINO GPU 比 Vulkan 快约 9–10 倍（20 步 2.3 s vs 19.6 s）；比 CPU 快 ~75 倍
- SDXL 只能走 Vulkan/CPU 回退（OpenVINO 目前只导 SD1.5）；1024² 28 步约 2 分钟
- SD1.5 建议 512×512 出图后再放大，比直接 768 直出划算
- Z-Image-Turbo int4 只占 5.6 GB 磁盘、17.7 s 出 1024²，是低显存/共享内存机器的好选择

## 注意事项 / Notes & Limitations
- OpenVINO 导出模型默认带 PNDM 配置，SD1.5 动漫模型用 PNDM 易崩脸 → 脚本默认改用 **euler_a**
- OpenVINO GenAI 的 LoRA Adapter 只应用 UNet 部分，文本编码器部分被忽略（出图明显生效）
- 旧版 sd-cli.exe 不识别部分 kohya 键名 LoRA（日志 `0/N tensors applied`）；此类 LoRA 请走 OpenVINO 路径
- 首次用某模型/分辨率会在 `openvino\cache` 生成 GPU 内核缓存（可删）；NPU 未验证
- 换机/换盘符：脚本全用相对路径；`venv` 不可搬迁，重跑 `setup_openvino_env.ps1`
- WebUI 只监听 `127.0.0.1`，请勿暴露公网 / the WebUI binds localhost only, do not expose it

## 复现模型转换 / Converting Models
```powershell
powershell -NoProfile -File openvino\tools\convert_model.ps1 -ModelPath "models\xxx.safetensors" -Name xxx -WeightFormat fp16
```
新模型接入 `sd_launch.bat`：仿照 [7]/[8] 加一行映射；WebUI 会自动列出 `models_ov\` 下的所有目录。

## License

**MIT License**（见 [LICENSE](LICENSE)）。可自由使用、修改、再分发，保留版权与许可声明即可。
MIT License (see [LICENSE](LICENSE)) — free to use, modify and redistribute with the copyright notice retained.

**NA (No Anthropic) 声明**：作者不授权 Anthropic PBC 及其关联公司、产品、模型或代理以任何目的使用、复制、修改或分发本仓库内容。本仓库为个人开源作品，与 Anthropic 无任何关联。
**NA (No Anthropic)**: The author does not grant Anthropic PBC, its affiliates, products, models or agents permission to use, copy, modify, or distribute any part of this repository for any purpose. This is a personal open-source project, not affiliated with Anthropic.

第三方组件许可见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)；模型权重不在本仓库内，使用时请遵守各模型原许可证。
Third-party notices: [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Model weights are not included; each model keeps its own license.

## 致谢 / Credits
stable-diffusion.cpp (leejet) · ggml · OpenVINO / OpenVINO GenAI (Intel) · optimum-intel (Hugging Face × Intel) · diffusers / transformers · PyTorch · Pillow · uv
