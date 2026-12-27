#!/usr/bin/env bash
# 在 macOS 的 iOS 模拟器里真实运行 App 并逐页截图（供 GitHub Actions 使用）
# 每次 simctl 调用都带硬超时（perl alarm），避免 Xcode 26 模拟器在某些 runner 上卡死整个任务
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

# run_to <秒> <命令...>：超时则杀掉子进程并返回 124
run_to() {
  local secs="$1"; shift
  perl -e 'alarm shift; exec @ARGV' "$secs" "$@"
}

echo "==> generate xcodeproj"
xcodegen generate

echo "==> pick simulator candidates"
CANDIDATES=$(python3 - <<'PY'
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
for runtime, name, udid in devs[:4]:
    print(f"CAND {udid} {name.replace(' ', '_')} {runtime.split('.')[-1]}")
PY
)
printf '%s\n' "$CANDIDATES"

echo "==> restart CoreSimulator service (clear stuck state)"
sudo pkill -9 -f CoreSimulatorService >/dev/null 2>&1 || true
sleep 3
run_to 60 xcrun simctl list runtimes 2>&1 | tail -n 8 || echo "simctl list runtimes timed out"

works() {
  # $1 = udid : 检查设备是否已 Booted
  local udid="$1"
  run_to 20 xcrun simctl list devices 2>/dev/null | grep -F "$udid" | grep -q "(Booted)"
}

UDID=""
for line in $CANDIDATES; do
  cand=$(printf '%s' "$line" | awk '{print $1}')
  echo "==> [$(date +%H:%M:%S)] try boot simulator $cand"
  run_to 30 xcrun simctl shutdown all >/dev/null 2>&1 || true
  set +e
  run_to 45 xcrun simctl boot "$cand"
  rc=$?
  set -e
  echo "    simctl boot rc=$rc"
  if [ "$rc" -eq 124 ]; then
    echo "    simctl boot timed out -> skip"
    continue
  fi
  set +e
  run_to 240 xcrun simctl bootstatus "$cand" -b
  rc=$?
  set -e
  echo "    bootstatus rc=$rc"
  if [ "$rc" -eq 0 ] || works "$cand"; then
    UDID="$cand"
    break
  fi
  echo "    boot failed / timeout for $cand"
done

if [ -z "$UDID" ]; then
  echo "==> no simulator could boot in time"
  exit 1
fi
echo "==> [$(date +%H:%M:%S)] simulator ready: $UDID"
run_to 20 xcrun simctl list devices | grep -F "$UDID" || true

run_to 20 xcrun simctl ui "$UDID" appearance light || true

run_to 30 xcrun simctl status_bar "$UDID" override --time "20:30" --dataNetwork wifi --wifiMode active --wifiBars 3 --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100 || true

echo "==> [$(date +%H:%M:%S)] build for simulator (Debug)"
rm -rf build_sim
set +e
run_to 900 xcodebuild \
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
  echo "===== simulator build failed (rc=$STATUS), last 140 lines ====="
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

echo "==> [$(date +%H:%M:%S)] install"
for i in 1 2 3; do
  if run_to 120 xcrun simctl install "$UDID" "$APP_PATH"; then break; fi
  echo "    install retry $i"
  sleep 8
done
sleep 2

shoot() {
  local name="$1"; shift
  run_to 20 xcrun simctl terminate "$UDID" "$BUNDLE_ID" >/dev/null 2>&1 || true
  sleep 1
  for t in 1 2 3; do
    if run_to 40 xcrun simctl launch "$UDID" "$BUNDLE_ID" "$@" -skipLocation >/dev/null 2>&1; then break; fi
    echo "    launch retry $t for $name"
    sleep 5
  done
  sleep 15
  run_to 40 xcrun simctl io "$UDID" screenshot "${OUT_DIR}/${name}.png"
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
shoot 03a-line3 -line 3
shoot 03c-line12 -line 12
shoot 03d-line18 -line 18
shoot 03e-line6 -line 6
shoot 03b-line3-station -line 3 -station "体育西路"
shoot 04-station -line 5 -station "淘金"
shoot 09-exits -line 2 -station "广州南站"
shoot 10-line14 -line 14
shoot 11-map13 -map 13
shoot 12-exitphoto -line 5 -station "淘金" -photoExit A
shoot 08-hours -hours 1
shoot 13-buslist -tab bus
shoot 14-busnearby -tab bus -nearbyBus
shoot 15-live -liveStation "体育西路"
shoot 16-allmap -map all
shoot 17-pills -tab plan -openPicker
shoot 18-departure -departure "5,淘金,0,08:10"
shoot 19-departure-sheet -departure "5,淘金,0,08:10" -openDeparture
shoot 20-pills-kecun -tab plan -openPicker -pickerQuery "客村"
shoot 21-pills-line11 -tab plan -openPicker -pickerLine 11

# 深色模式对照（验证浅色 / 深色都正常）
run_to 20 xcrun simctl ui "$UDID" appearance dark || true
shoot 22-home-dark
shoot 23-line3-dark -line 3
run_to 20 xcrun simctl ui "$UDID" appearance light || true

ls -lh "$OUT_DIR"

# 压成 JPEG（长边 1400，质量 82），减小产物体积
for f in "$OUT_DIR"/*.png; do
  [ -f "$f" ] || continue
  sips -Z 1400 -s format jpeg -s formatOptions 82 "$f" --out "${f%.png}.jpg" >/dev/null
  rm -f "$f"
done

ls -lh "$OUT_DIR"