@echo off
rem ============================================================
rem  sd.cpp WebUI - 网页出图界面（文生图/图生图/局部重绘/提示词库）
rem  复用 openvino\venv 与 GPU 内核缓存，不影响原有命令行用法
rem  可选参数:  --port 8899 换端口   --no-browser 不自动开浏览器
rem ============================================================
cd /d "%~dp0"
"..\openvino\venv\Scripts\python.exe" sd_webui.py %*
if errorlevel 1 pause