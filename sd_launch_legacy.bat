@echo off
setlocal enabledelayedexpansion
title Stable Diffusion - Portable (iGPU / CPU + LoRA)
cd /d "%~dp0"

set "MODELS=%~dp0models"
set "OUTROOT=%~dp0output"
if not exist "%OUTROOT%" mkdir "%OUTROOT%"

REM ===========================================================
REM  sd_launch.bat MODEL BACKEND "PROMPT" W H STEPS SEED COUNT
REM  (no arguments = interactive menu)
REM  MODEL: 7 = 7th_anime_v3_B_fp16   8 = mistoonAnime_v10
REM ===========================================================
if not "%~1"=="" goto CLIMODE

:GOMENU
set "MODEL="
set "MODELPATH="
set "W="
set "H="
set "BACKEND="
set "PROMPT="
set "COUNT="
set "SEED="
set "STEPS="
set "LORASEL="

cls
echo ============================================================
echo    Stable Diffusion   -   Intel Iris Xe / CPU   (Portable)
echo ============================================================
echo.
echo   [7]  7th_anime_v3_B            SD1.5   1.99 GB   TV anime
echo   [8]  mistoonAnime_v10          SD1.5   1.99 GB   clean anime
echo   [0]  Exit
echo.
set "MC="
set /p "MC=Choose model [7]: "
if not defined MC goto EOFEXIT
if "!MC!"=="0" goto EOFEXIT
if "!MC!"=="" set "MC=7"

echo.
echo   Backend:
echo     [1] GPU  -  Vulkan iGPU   FAST, recommended
echo     [2] CPU  -  all cores     SLOW
echo.
set "BE="
set /p "BE=Choose backend [1]: "
if not defined BE goto EOFEXIT
if "!BE!"=="" set "BE=1"
if "!BE!"=="2" (set "BACKEND=cpu") else (set "BACKEND=vulkan0")
if /i "!BACKEND!"=="cpu" (set "OPTARGS=") else (set "OPTARGS=--diffusion-fa --diffusion-conv-direct --disable-segmented-compute --eager-load")

echo.
set "PROMPT="
set /p "PROMPT=Prompt (empty = default): "
if not defined PROMPT set "PROMPT=a red apple on a wooden table, soft daylight, photograph"

echo.
echo   Size: [1] 512x512  [2] 768x768  [3] 512x768 portrait  [4] 768x512 landscape
set "SC="
set /p "SC=Choose size [1]: "
if not defined SC set "SC=1"
if "!SC!"=="2" (set "W=768" & set "H=768")
if "!SC!"=="3" (set "W=512" & set "H=768")
if "!SC!"=="4" (set "W=768" & set "H=512")
if not defined W (set "W=512" & set "H=512")

echo.
set /p "STEPS=Steps [20]: "
if not defined STEPS set "STEPS=20"
set /p "SEED=Seed (empty = random): "
if not defined SEED set "SEED=-1"
set /p "COUNT=How many images [1]: "
if not defined COUNT set "COUNT=1"

call :SCANLORA
echo.
echo   LoRA (only working "diffusers" format is listed):
if "!LN!"=="0" echo     (none found)
for /l %%i in (1,1,!LN!) do echo     [%%i]  !LNM%%i!
echo     [0]  no LoRA
echo.
set "LS="
set /p "LS=Choose LoRA [0]: "
if not defined LS goto EOFEXIT
if "!LS!"=="" set "LS=0"
if not "!LS!"=="0" (
  if not defined LNM!LS! (
    echo   [WARN] invalid choice, using no LoRA
    set "LS=0"
  )
)
if "!LS!"=="0" (
  set "LORASEL="
) else (
  set "LORASEL=!LNM%LS%!|!LRD%LS%!"
)
goto PICKMODEL

:CLIMODE
set "MC=%~1"
set "BE=%~2"
if "%~2"=="" set "BE=gpu"
if "%~3"=="" (set "PROMPT=a red apple on a wooden table, soft daylight, photograph") else (set "PROMPT=%~3")
if "%~4"=="" (set "W=512") else (set "W=%~4")
if "%~5"=="" (set "H=512") else (set "H=%~5")
if "%~6"=="" (set "STEPS=20") else (set "STEPS=%~6")
if "%~7"=="" (set "SEED=-1") else (set "SEED=%~7")
if "%~8"=="" (set "COUNT=1") else (set "COUNT=%~8")
if /i "!BE!"=="cpu" (set "BACKEND=cpu") else (set "BACKEND=vulkan0")
if /i "!BACKEND!"=="cpu" (set "OPTARGS=") else (set "OPTARGS=--diffusion-fa --diffusion-conv-direct --disable-segmented-compute --eager-load")
set "LORASEL="
goto PICKMODEL

:PICKMODEL
if "!MC!"=="7" set "MODEL=7th_anime_v3_B_fp16.safetensors"
if "!MC!"=="8" set "MODEL=mistoonAnime_v10.safetensors"
if not defined MODEL (
  echo.
  echo [ERROR] Unknown model number: !MC!
  pause
  goto GOMENU
)
set "MODELPATH=%MODELS%\!MODEL!"
if not exist "!MODELPATH!" (
  echo.
  echo [ERROR] Model file not found:
  echo         !MODELPATH!
  echo.
  pause
  goto GOMENU
)

set "LORAARG="
set "LORANOTE=none"
if defined LORASEL (
  for /f "tokens=1,2 delims=|" %%a in ("!LORASEL!") do (
    set "LNAME=%%a"
    set "LDIR=%%b"
  )
  set "LORAARG= --lora-model-dir "!LDIR!""
  set "LORAW=1"
  set /p "LORAW=LoRA weight [1]: "
  if not defined LORAW set "LORAW=1"
  set "PROMPT=!PROMPT!<lora:!LNAME!:!LORAW!>"
  set "LORANOTE=!LNAME! (weight !LORAW!)"
)

for /f "usebackq delims=" %%I in (`powershell -NoProfile -Command "Get-Date -Format yyyyMMdd_HHmmss"`) do set "STAMP=%%I"
if not defined STAMP set "STAMP=run"
set "OUTDIR=%OUTROOT%\!STAMP!"
if not exist "!OUTDIR!" mkdir "!OUTDIR!"

echo.
echo ------------------------------------------------------------
echo  Model   : !MODEL!
echo  Backend : !BACKEND!
echo  Size    : !W! x !H!    Steps: !STEPS!    Seed: !SEED!
echo  Count   : !COUNT! image^(s^)
echo  LoRA    : !LORANOTE!
echo  Prompt  : !PROMPT!
echo  Save to : !OUTDIR!
echo ------------------------------------------------------------
echo  Please wait...
echo.

if /i "!COUNT!"=="1" ( set "OUTPAT=!OUTDIR!\img_%%03d.png" ) else ( set "OUTPAT=!OUTDIR!\batch_%%03d.png" )

"%~dp0sd-cli.exe" ^
  -m "!MODELPATH!" ^
  -p "!PROMPT!" ^
  -n "blurry, low quality, watermark, text, deformed" ^
  --steps !STEPS! --cfg-scale 7 ^
  -W !W! -H !H! -s !SEED! -b !COUNT! ^
  -o "!OUTPAT!" ^
  --backend !BACKEND! !OPTARGS! ^
  --vae-tiling ^
  --log-level info!LORAARG!

echo.
echo ============================================================
echo  DONE.  !COUNT! image^(s^) saved to:
echo  !OUTDIR!
echo  (previous images are kept - nothing was deleted)
echo ============================================================
start "" "!OUTDIR!"

if not "%~1"=="" ( ping -n 4 127.0.0.1 >nul & goto EOFEXIT )
echo.
pause
goto GOMENU

:SCANLORA
set "LN=0"
for /l %%i in (1,1,20) do ( set "LNM%%i=" & set "LRD%%i=" )
for /f "usebackq tokens=1,2,3 delims=|" %%a in (`powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0list_lora.ps1"`) do (
  set "LNM%%a=%%b"
  set "LRD%%a=%%c"
  set "LN=%%a"
)
exit /b 0

:EOFEXIT
endlocal
exit /b 0
