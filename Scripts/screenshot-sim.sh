#!/usr/bin/env bash
# 在 macOS 的 iOS 模拟器里真实运行 App 并逐页截图（供 GitHub Actions 使用）
set -euo pipefail
cd "$(dirname "$0")/.."

# 优先使用带 iOS 26 SDK 的最新 Xcode（iOS 26.2 模拟器可呈现原生 Liquid Glass 效果）
if ls -d /Applications/Xcode*.app >/dev/null 2>&1; then
  XC=$(ls -d /Applications/Xcode*.app | sort -V | tail -n 1)
  echo "==> select Xcode: $XC"
  sudo xcode-select -s "$XC/Contents/Developer" || true
fi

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
    # 优先 iOS 26 运行时（原生 Liquid Glass）
    if "26" in runtime:
        s += 60
    for i, key in enumerate(["iPhone 17 Pro", "iPhone 17", "iPhone 16 Pro", "iPhone 16", "iPhone 15 Pro", "iPhone 15"]):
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
  sleep 8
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

# 压成 JPEG（长边 1400，质量 82），减小产物体积
for f in "$OUT_DIR"/*.png; do
  [ -f "$f" ] || continue
  sips -Z 1400 -s format jpeg -s formatOptions 82 "$f" --out "${f%.png}.jpg" >/dev/null
  rm -f "$f"
done

ls -lh "$OUT_DIR"