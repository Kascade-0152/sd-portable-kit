#!/usr/bin/env bash
# Download the official stable-diffusion.cpp macOS arm64 build (with Metal backend)
# into bin/mac/.
#
#   bash macos/get_sdcpp_macos.sh
#
# The script asks the GitHub API for the newest release and picks the
# "Darwin ... arm64" zip (same build I checked: libstable-diffusion.dylib contains
# the ggml Metal backend: ggml_metal_* / MTLCreateSystemDefaultDevice).
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p bin/mac
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

URL="$(python3 - <<'PY'
import json, urllib.request
req = urllib.request.Request(
    "https://api.github.com/repos/leejet/stable-diffusion.cpp/releases/latest",
    headers={"User-Agent": "sd-portable-kit"})
rel = json.load(urllib.request.urlopen(req, timeout=60))
cands = [a for a in rel["assets"] if "Darwin" in a["name"] and "arm64" in a["name"]]
if not cands:
    raise SystemExit("no Darwin arm64 asset in release " + str(rel.get("tag_name", "?")))
print(cands[0]["browser_download_url"])
PY
)"
echo "Downloading: $URL"
curl -fL --retry 3 -o "$TMP/sdcpp.zip" "$URL"
unzip -o -q "$TMP/sdcpp.zip" -d bin/mac
chmod +x bin/mac/sd-cli bin/mac/sd-server 2>/dev/null || true
echo "Done -> bin/mac/"
ls -lh bin/mac/ | head -n 20
echo
echo "Next: put models in models/ and run:  bash macos/sd_launch_mac.sh"
