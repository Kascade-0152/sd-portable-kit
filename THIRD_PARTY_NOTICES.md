# Third-party notices

本仓库的脚本通过命令行调用 / 导入以下第三方软件。本仓库**不包含**它们的二进制或源码副本，
仅依赖用户自行安装。列出对应项目与许可，供合规参考：

| 组件 | 用途 | 许可 | 来源 |
|---|---|---|---|
| stable-diffusion.cpp（leejet） | `sd-cli.exe` / `sd-server.exe` / `stable-diffusion.dll`（Vulkan/CPU 回退引擎） | MIT | https://github.com/leejet/stable-diffusion.cpp |
| ggml | sd.cpp 的 `ggml*.dll` 计算后端 | MIT（见上游 `LICENSE` / `ggml.txt`） | https://github.com/ggml-org/ggml |
| OpenVINO / OpenVINO GenAI / openvino-tokenizers（Intel） | OpenVINO 推理引擎与 `openvino_genai` Python 包 | Apache-2.0 | https://github.com/openvinotoolkit/openvino , https://github.com/openvinotoolkit/openvino.genai |
| optimum-intel（Hugging Face × Intel） | 模型转换/导出（`optimum-cli export openvino`） | Apache-2.0 | https://github.com/huggingface/optimum-intel |
| diffusers / transformers（Hugging Face） | `convert_to_diffusers.py` 加载单文件权重 | Apache-2.0 | https://github.com/huggingface/diffusers , https://github.com/huggingface/transformers |
| PyTorch | 模型转换时张量运算 | BSD-3-Clause | https://github.com/pytorch/pytorch |
| Pillow | 图像读写 | MIT-CMU (HPND) | https://python-pillow.org |
| NumPy | 数组处理 | BSD-3-Clause | https://numpy.org |
| libwebp / libsharpyuv | 随 sd.cpp 发布的动态库（`libwebp*.dll` 等） | BSD-3-Clause | https://chromium.googlesource.com/webm/libwebp |
| uv（Astral） | 创建 Python 虚拟环境（`setup_openvino_env.ps1`） | Apache-2.0 / MIT | https://github.com/astral-sh/uv |

## 关于模型权重与 LoRA

- 本仓库**不包含任何模型权重、LoRA 权重或生成图片**。
- 用户自行下载的模型（checkpoint）与 LoRA 受各自原始许可证约束
  （如 CreativeML OpenRAIL、OpenRAIL++、CDLA-Permissive、Apache-2.0 等），
  使用与分发时请遵守对应条款。
- `webui/` 与脚本仅在本机 `127.0.0.1` 提供服务，请勿暴露到公网。

## 转换产物示例

把本仓库 OpenVINO 引擎与转换流程用于公开模型时，若发布转换后的 OpenVINO 模型，
请保留原模型作者署名、原许可证全文，并声明「仅格式转换、非官方」。
