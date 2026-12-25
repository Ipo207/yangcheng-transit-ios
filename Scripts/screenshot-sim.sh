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
# 输出前 4 个候选，并标注运行时名便于排查
seen_runtime = set()
out = []
for runtime, name, udid in devs:
    print(f"# candidate: {name} {runtime} {udid}", flush=True)
    out.append(udid)
print("---")
for udid in out[:4]:
    print(udid)
PY
)
CANDIDATE_INFO=$(printf '%s\n' "$CANDIDATES" | grep '^# ' || true)
CANDIDATE_IDS=$(printf '%s\n' "$CANDIDATES" | awk 'f{print} /^---$/{f=1}')
printf '%s\n' "$CANDIDATE_INFO"

device_state() {
  xcrun simctl list devices | grep -F "$1" | grep -oE '\([A-Za-z]+\)' | tail -n 1 | tr -d '()'
}

# 启动一台模拟器：先 boot，再打开 Simulator.app 提供图形上下文，轮询等待 Booted + SpringBoard 就绪
boot_one() {
  local udid="$1"
  xcrun simctl shutdown all >/dev/null 2>&1 || true
  xcrun simctl boot "$udid" >/dev/null 2>&1 || true
  open -a Simulator --args -CurrentDeviceUDID "$udid" >/dev/null 2>&1 || true
  local i state
  for i in $(seq 1 120); do
    state=$(device_state "$udid" || true)
    if [ "$state" = "Booted" ]; then break; fi
    sleep 2
  done
  state=$(device_state "$udid" || true)
  echo "    state after wait: $state"
  if [ "$state" != "Booted" ]; then
    return 1
  fi
  # 等待 SpringBoard 起来（最多 90 秒）
  local j
  for j in $(seq 1 45); do
    if xcrun simctl spawn "$udid" launchctl list 2>/dev/null | grep -q "com.apple.SpringBoard"; then
      sleep 6
      return 0
    fi
    sleep 2
  done
  sleep 6
  return 0
}

UDID=""
for cand in $CANDIDATE_IDS; do
  echo "==> try boot simulator $cand"
  if boot_one "$cand"; then
    UDID="$cand"
    break
  fi
  echo "    boot timeout / failed: $cand"
done
if [ -z "$UDID" ]; then
  echo "==> no simulator could boot in time"
  exit 1
fi
echo "simulator udid: $UDID"
xcrun simctl list devices | grep -F "$UDID" || true
open -a Simulator >/dev/null 2>&1 || true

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
for i in 1 2 3 4 5; do
  if xcrun simctl install "$UDID" "$APP_PATH"; then break; fi
  echo "    install retry $i"
  sleep 10
done
sleep 2

shoot() {
  local name="$1"; shift
  xcrun simctl terminate "$UDID" "$BUNDLE_ID" >/dev/null 2>&1 || true
  sleep 1
  for t in 1 2 3; do
    if xcrun simctl launch "$UDID" "$BUNDLE_ID" "$@" >/dev/null 2>&1; then break; fi
    echo "    launch retry $t for $name"
    sleep 5
  done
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