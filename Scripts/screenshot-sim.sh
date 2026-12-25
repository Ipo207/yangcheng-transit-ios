#!/usr/bin/env bash
# 在 macOS 的 iOS 模拟器里真实运行 App 并逐页截图（供 GitHub Actions 使用）
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="YangchengTransit"
BUNDLE_ID="com.ipo207.yangchengtransit"
OUT_DIR="screenshots"

mkdir -p Support "$OUT_DIR"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "==> installing xcodegen"
  brew install xcodegen
fi

echo "==> xcode version"
xcodebuild -version

echo "==> generate xcodeproj"
xcodegen generate

echo "==> pick simulator device"
UDID=$(python3 - <<'PY'
import json, subprocess
data = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))
devs = []
for runtime, items in data.get("devices", {}).items():
    if "iOS" not in runtime:
        continue
    for d in items:
        if d.get("isAvailable") and d.get("name", "").startswith("iPhone"):
            devs.append((runtime, d["name"], d["udid"]))
def score(entry):
    runtime, name, _ = entry
    s = 0
    for i, key in enumerate(["iPhone 16 Pro", "iPhone 16", "iPhone 15 Pro", "iPhone 15", "iPhone 17 Pro"]):
        if name == key:
            s += 100 - i
    if "Pro" in name:
        s += 5
    return s
devs.sort(key=score, reverse=True)
if not devs:
    raise SystemExit("no iPhone simulator available")
print(devs[0][2])
PY
)
echo "simulator udid: $UDID"
xcrun simctl list devices | grep -F "$UDID" || true

echo "==> boot simulator"
xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b

xcrun simctl status_bar "$UDID" override --time "20:30" --dataNetwork wifi --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100 || true

echo "==> build for simulator (Debug)"
rm -rf build_sim
set +e
xcodebuild \
  -project "${APP_NAME}.xcodeproj" \
  -scheme "${APP_NAME}" \
  -configuration Debug \
  -sdk iphonesimulator \
  -destination "platform=iOS Simulator,id=${UDID}" \
  -derivedDataPath build_sim \
  CODE_SIGNING_ALLOWED=NO \
  build > build_sim.log 2>&1
STATUS=$?
set -e
if [ "$STATUS" -ne 0 ]; then
  echo "===== simulator build failed, last 140 lines ====="
  tail -n 140 build_sim.log
  grep -n "error:" build_sim.log | head -n 60 || true
  exit "$STATUS"
fi
tail -n 6 build_sim.log

APP_PATH="build_sim/Build/Products/Debug-iphonesimulator/${APP_NAME}.app"
if [ ! -d "$APP_PATH" ]; then
  echo "app not found: $APP_PATH"
  find build_sim/Build/Products -maxdepth 3 2>/dev/null | head -n 40 || true
  exit 1
fi

echo "==> install"
xcrun simctl install "$UDID" "$APP_PATH"
sleep 2

shoot() {
  local name="$1"; shift
  xcrun simctl terminate "$UDID" "$BUNDLE_ID" >/dev/null 2>&1 || true
  sleep 1
  xcrun simctl launch "$UDID" "$BUNDLE_ID" "$@" >/dev/null
  sleep 5
  xcrun simctl io "$UDID" screenshot "${OUT_DIR}/${name}.png"
  echo "shot: ${name}.png"
}

# 先冷启动一次首页
shoot 01-home
# 底部五标签
shoot 02-metro -tab metro
shoot 05-planner -plan "体育西路>广州南站"
shoot 06-bus -bus 38
shoot 07-map -map 5
# 二级页面
shoot 03-line13 -line 13
shoot 04-station -line 5 -station "淘金"
shoot 08-hours -hours 1

ls -lh "$OUT_DIR"
python3 - <<'PY'
import glob
from pathlib import Path
for p in sorted(glob.glob("screenshots/*.png")):
    b = Path(p).read_bytes()
    w = int.from_bytes(b[16:20], "big"); h = int.from_bytes(b[20:24], "big")
    print(p, len(b), f"{w}x{h}")
PY