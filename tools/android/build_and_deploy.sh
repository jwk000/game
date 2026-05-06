#!/usr/bin/env bash
##
## Clash of Races - Android Debug Build & Deploy Pipeline
##
## Builds the debug APK via Godot headless export, then optionally
## pushes + installs + launches on the connected device.
##
## Prereqs (one-time setup, see docs/10-development-plan/android-build-setup.md):
##   - Godot 4.6.2 stable on PATH
##   - Android export templates installed at:
##       ~/Library/Application Support/Godot/export_templates/4.6.2.stable/
##   - Android SDK at ~/Library/Android/sdk (build-tools 36.1.0+, platform-tools)
##   - JDK 17 at ~/jdk17/jdk-17.0.13+11/Contents/Home
##   - Debug keystore at:
##       ~/Library/Application Support/Godot/keystores/debug.keystore
##
## Usage:
##   tools/android/build_and_deploy.sh [build|deploy|both]
##     build  - Export APK only
##     deploy - Install + launch (assumes APK exists)
##     both   - Default: build + deploy
##
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ADB="${HOME}/Library/Android/sdk/platform-tools/adb"
APK_PATH="${REPO_ROOT}/build/android/clash_of_races_debug.apk"
PRESET_NAME="Android Debug"
PACKAGE_NAME="com.happyelements.clashofraces"
LAUNCH_ACTIVITY="${PACKAGE_NAME}/com.godot.game.GodotAppLauncher"

ACTION="${1:-both}"

G='\033[0;32m'; Y='\033[0;33m'; R='\033[0;31m'; N='\033[0m'

banner() { printf "${G}>>> %s${N}\n" "$1"; }
warn()   { printf "${Y}[WARN] %s${N}\n" "$1"; }
fail()   { printf "${R}[FAIL] %s${N}\n" "$1" >&2; exit 1; }

ensure_godot() {
  command -v godot >/dev/null 2>&1 || fail "godot not on PATH"
}

build_apk() {
  banner "Building APK via Godot export..."
  cd "${REPO_ROOT}"
  mkdir -p build/android
  # --export-debug builds debug-signed APK using preset's debug keystore.
  godot --headless --export-debug "${PRESET_NAME}" "${APK_PATH}"
  [[ -f "${APK_PATH}" ]] || fail "APK not produced at ${APK_PATH}"
  local size=$(du -h "${APK_PATH}" | cut -f1)
  banner "APK built: ${APK_PATH} (${size})"
}

deploy_apk() {
  [[ -x "${ADB}" ]] || fail "adb not found at ${ADB}"
  [[ -f "${APK_PATH}" ]] || fail "APK not found at ${APK_PATH}; run with 'build' first"

  banner "Checking device..."
  local devices
  devices=$("${ADB}" devices | tail -n +2 | grep -c "device$" || true)
  [[ "${devices}" -ge 1 ]] || fail "No Android device connected (need USB debugging on)"

  banner "Pushing APK to /data/local/tmp..."
  "${ADB}" push "${APK_PATH}" "/data/local/tmp/cor.apk" >/dev/null

  banner "Installing via 'pm install -r' (more reliable on Honor/Huawei)..."
  local install_result
  install_result=$("${ADB}" shell pm install -r -t /data/local/tmp/cor.apk 2>&1 | tail -1)
  echo "  -> ${install_result}"
  [[ "${install_result}" == *"Success"* ]] || fail "Install failed: ${install_result}"

  banner "Launching ${LAUNCH_ACTIVITY}..."
  "${ADB}" logcat -c
  "${ADB}" shell am start -n "${LAUNCH_ACTIVITY}" >/dev/null
  sleep 4

  local pid
  pid=$("${ADB}" shell pidof "${PACKAGE_NAME}" 2>/dev/null || true)
  [[ -n "${pid}" ]] || fail "App did not start (no pid). Check logcat."
  banner "App running. PID=${pid}"

  banner "First 5s of Godot logs:"
  "${ADB}" logcat -d | grep -E "godot " | head -20 || true
}

case "${ACTION}" in
  build)  ensure_godot; build_apk ;;
  deploy) deploy_apk ;;
  both)   ensure_godot; build_apk; deploy_apk ;;
  *)      fail "Unknown action '${ACTION}'. Use: build | deploy | both" ;;
esac

banner "Done."
