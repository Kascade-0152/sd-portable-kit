# Convert a single-file SD1.5 checkpoint (.safetensors) into an OpenVINO model
# usable by openvino\ov_generate.py (and sd_launch.bat).
# Default weight format is fp16 (best quality; same speed as int8 on Arc B370 XMX).
#
# Usage:
#   powershell -NoProfile -File convert_model.ps1 -ModelPath "models\my_model.safetensors"
#   powershell -NoProfile -File convert_model.ps1 -ModelPath "..." -Name my_model -WeightFormat fp16
#
# Result: models_ov\<Name>_fp16\
param(
    [Parameter(Mandatory = $true)][string]$ModelPath,
    [string]$Name = "",
    [ValidateSet("fp16", "int8", "int4", "fp32")]
    [string]$WeightFormat = "fp16"
)

$ErrorActionPreference = "Stop"
$tools = Split-Path -Parent $MyInvocation.MyCommand.Path
$openvinoDir = Split-Path -Parent $tools
$root = Split-Path -Parent $openvinoDir

if (-not (Test-Path -LiteralPath $ModelPath)) { throw "Model not found: $ModelPath" }
if (-not $Name) { $Name = [System.IO.Path]::GetFileNameWithoutExtension($ModelPath) }

$py = Join-Path $tools "convert-venv\Scripts\python.exe"
if (-not (Test-Path -LiteralPath $py)) { throw "Conversion Python not found: $py" }

$work = Join-Path $tools "_work\$Name-diffusers"
$out = Join-Path $root "models_ov\${Name}_$WeightFormat"
$conv = Join-Path $tools "convert_to_diffusers.py"

$env:HF_HUB_OFFLINE = "1"

Write-Host "[1/2] Converting checkpoint to diffusers format..."
& $py $conv $ModelPath $work
if ($LASTEXITCODE -ne 0) { throw "diffusers conversion failed ($LASTEXITCODE)" }

Write-Host "[2/2] Exporting OpenVINO $WeightFormat model to $out ..."
& $py -m optimum.commands.optimum_cli export openvino --model $work --task text-to-image --library diffusers --weight-format $WeightFormat $out
if ($LASTEXITCODE -ne 0) { throw "OpenVINO export failed ($LASTEXITCODE)" }

Write-Host "Removing intermediate diffusers folder: $work"
Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
Write-Host "DONE -> $out"
