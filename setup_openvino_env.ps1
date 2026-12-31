# Create the two Python venvs used by this kit (runtime + conversion) with uv.
# Tested with: openvino / openvino-genai / openvino-tokenizers 2026.5.1,
#              optimum-intel 2.4.1, Python 3.12
# Usage:  powershell -NoProfile -File setup_openvino_env.ps1
$ErrorActionPreference = "Stop"

if (-not (Get-Command uv -ErrorAction SilentlyContinue)) {
    throw "uv not found. Install: https://docs.astral.sh/uv/getting-started/installation/"
}

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$rt = Join-Path $root "openvino\venv"
$cv = Join-Path $root "openvino\tools\convert-venv"

Write-Host "[1/4] runtime venv -> $rt"
if (-not (Test-Path -LiteralPath $rt)) { uv venv --python 3.12 $rt }
uv pip install --python (Join-Path $rt "Scripts\python.exe") `
    "openvino==2026.5.1" "openvino-genai==2026.5.1.0" "openvino-tokenizers==2026.5.1.0" `
    pillow numpy

Write-Host "[2/4] conversion venv -> $cv"
if (-not (Test-Path -LiteralPath $cv)) { uv venv --python 3.12 $cv }
uv pip install --python (Join-Path $cv "Scripts\python.exe") "optimum-intel[openvino,diffusers]==2.4.1"

Write-Host "[3/4] creating runtime folders"
foreach ($d in "models", "models_ov", "loras", "output", "openvino\cache") {
    New-Item -ItemType Directory -Force -Path (Join-Path $root $d) | Out-Null
}

Write-Host "[4/4] done."
Write-Host "  runtime : $rt"
Write-Host "  convert : $cv"
Write-Host "Next: place sd.cpp binaries + a checkpoint in models\ and run sd_launch.bat"
