sd.cpp WebUI — 轻量网页出图界面
================================
启动: 双击 启动网页版UI.bat（自动打开 http://127.0.0.1:8765）
     命令行: ..\openvino\venv\Scripts\python.exe sd_webui.py [--port 8765] [--no-browser]
     端口被占用时服务会提示；换一个端口或关掉旧窗口即可。

功能
----
* 文生图 / 图生图 / 局部重绘（局部重绘=红色笔涂抹要改的区域，白=重绘）
* 提示词库: 左侧调好参数 → 右侧起名字"保存"，之后一点即载入全部参数(含模型/LoRA/步数)
* LoRA: "＋添加"勾选，chips 上可单独调权重(0.1~2)；也支持在提示词里直接写 <lora:名字:权重>
* 图库: 本次所有出图(output\webui\)，点开可选"用于图生图/用作重绘底图/设为当前结果"
* 模型: models_ov 下全部模型；采样器固定 euler_a（与命令行一致，PNDM 崩脸）

说明
----
* 引擎与命令行完全相同: 复用 openvino\venv、models_ov、loras、openvino\cache(GPU内核缓存)
* 模型常驻内存: 换模型或换 LoRA 组合后第一次生成要重新加载(几秒~1分钟)，之后 512x512 约2.4秒/张
* 同一时间只跑一张图(单 GPU)，多个请求自动排队
* 局部重绘走 OpenVINO 原生 InpaintingPipeline(蒙版外像素完全保留)；极端情况下自动回退
  "img2img全图重绘+蒙版羽化贴回"(结果信息会标"混合修补")
* 提示词存 webui\prompts.json；出图存 ..\output\webui\
* 不影响原有使用: sd_launch.bat / ov_generate.py / 命令行参数均未改动
* 冒烟测试: 先起服务，再 ..\openvino\venv\Scripts\python.exe _smoke_test.py
FLUX / Qwen-Image 适配（2026-12-24 核实）
-----------------------------------------
* 已装 openvino_genai 2026.5.1 内含 Flux/Flux2 与 QwenImage/21 管线及文本编码器
  (Qwen2.5-VL / Qwen3TextEncoder / T5)，convert-venv 的 optimum-intel 可导出
  OVFluxPipeline / OVFluxImg2ImgPipeline / OVFluxFillPipeline / OVQwenImagePipeline 等。
* 本 WebUI 对模型目录通用: 转好的 OV 模型放进 models_ov\ 即自动出现在模型下拉里, 无需改代码。
  采样器已按模型族自动处理: SD1.x/SDXL 强制 euler_a, flow-matching 系(FLUX/Qwen/SD3)用自带调度器。
* 注意: convert_model.ps1 只吃 SD1.5 单文件; FLUX/Qwen 要用 optimum-cli 直接从 HF 仓库或
  本地 diffusers 目录导出, 且 32GB 共享内存必须选 int8/int4 (fp16 装不下):
    convert-venv\Scripts\python.exe -m optimum.commands.optimum_cli export openvino \
      --model black-forest-labs/FLUX.1-schnell --task text-to-image --weight-format int8 ..\models_ov\flux_schnell_int8
* 参数差异: FLUX dev 建议 cfg≈3.5 / 20~28步, schnell cfg≈1 / 4步; 与 SD1.5 的 cfg 7 不同。
* 硬件现实: Arc B370 核显跑 FLUX schnell(int8) 估计秒级~十几秒/张、dev 分钟级, 可玩;
  Qwen-Image (20B DiT + 7B VL 编码器) 内存需 int4 才勉强, 速度分钟~几十分钟/张, 不推荐本机跑。