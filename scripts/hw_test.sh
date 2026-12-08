#!/usr/bin/env bash
# i-Cart mini 実機テスト(環境 → デバイス → 起動 → トピック → 低速走行)
#
#   ~/icart_ws/src/icart_mini_ros2/scripts/hw_test.sh
#
# Options:
#   --no-lidar   LiDAR をテストしない
#   --no-motion  走行テストをしない(車輪は回らない)
#   --yes        走行テスト前の確認を省略
#   --sim        実機なし(ypspur-coordinator --without-device)で動作確認
#
# 結果は ~/icart_hw_test_<日時>.txt に保存される。
set -u

LIDAR=1; MOTION=1; YES=0; SIM=0
for a in "$@"; do
  case "$a" in
    --no-lidar) LIDAR=0 ;;
    --no-motion) MOTION=0 ;;
    --yes) YES=1 ;;
    --sim) SIM=1 ;;
    -h|--help) sed -n 2,13p "$0"; exit 0 ;;
    *) echo "unknown option: $a" >&2; exit 2 ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WS_DIR="$(cd "$SCRIPT_DIR/../../.." && pwd)"
STAMP=$(date +%Y%m%d_%H%M%S)
REPORT="$HOME/icart_hw_test_${STAMP}.txt"
LAUNCH_LOG="$HOME/icart_hw_test_${STAMP}_launch.log"
exec > >(tee "$REPORT") 2>&1

PASS=0; FAIL=0; LAUNCH_PID=""
ok()   { echo "  [OK]   $*"; PASS=$((PASS+1)); }
ng()   { echo "  [NG]   $*"; FAIL=$((FAIL+1)); }
info() { echo "         $*"; }
step() { echo; echo "== $* =="; }

cleanup() {
  if [ -n "$LAUNCH_PID" ] && kill -0 "$LAUNCH_PID" 2>/dev/null; then
    kill -INT -- "-$LAUNCH_PID" 2>/dev/null
    for _ in $(seq 1 50); do kill -0 "$LAUNCH_PID" 2>/dev/null || break; sleep 0.1; done
    kill -KILL -- "-$LAUNCH_PID" 2>/dev/null
  fi
}
trap cleanup EXIT
trap 'echo; echo "中断しました"; exit 130' INT TERM

finish() {
  cleanup; LAUNCH_PID=""
  step "結果"
  echo "  PASS: $PASS   NG: $FAIL"
  if [ -s "$LAUNCH_LOG" ]; then
    echo; echo "--- launch ログ(末尾40行) ---"; tail -n 40 "$LAUNCH_LOG"
  fi
  echo; echo "レポート: $REPORT"
  echo "launch ログ全体: $LAUNCH_LOG"
  exit $(( FAIL > 0 ))
}

echo "i-Cart mini hardware test  $(date '+%F %T')  host=$(hostname)"
[ "$SIM" = 1 ] && echo "*** シミュレーションモード (--sim): 実機には接続しません ***"

# ---------------------------------------------------------------------------
step "1. 環境"
. /etc/os-release
info "OS: ${PRETTY_NAME}   kernel: $(uname -r)"
case "${VERSION_ID}" in
  24.04) DISTRO=jazzy;  ok "Ubuntu 24.04 (ROS 2 Jazzy)" ;;
  22.04) DISTRO=humble; ok "Ubuntu 22.04 (ROS 2 Humble, サポートは 2027-05 まで)" ;;
  *) DISTRO=""; ng "未対応の OS です (${VERSION_ID})。Ubuntu 24.04 / 22.04 が必要"; finish ;;
esac
if [ -f "/opt/ros/${DISTRO}/setup.bash" ] && [ -f "$WS_DIR/install/setup.bash" ]; then
  set +u; . "/opt/ros/${DISTRO}/setup.bash"; . "$WS_DIR/install/setup.bash"; set -u
  ok "ROS 2 ${DISTRO} とワークスペース ($WS_DIR)"
else
  ng "ROS 2 ${DISTRO} またはビルド済みワークスペースがありません → setup.sh を実行してください"
  finish
fi
command -v ypspur-coordinator >/dev/null && ok "ypspur-coordinator: $(command -v ypspur-coordinator)" \
  || { ng "ypspur-coordinator が見つかりません"; finish; }
if id -nG | grep -qw dialout; then ok "dialout グループ(このログインで有効)"
elif id -nG "$USER" | grep -qw dialout; then ng "dialout に追加済みだが未反映 → ログアウトして再ログイン"
else info "dialout グループ外(udev ルールの MODE=0666 で動く場合もあります)"; fi
if [ -d "$SCRIPT_DIR/../.git" ]; then
  info "リポジトリ: $(git -C "$SCRIPT_DIR/.." log -1 --format='%h %cd' --date=short)"
fi

# ---------------------------------------------------------------------------
step "2. デバイス"
if command -v lsusb >/dev/null; then
  lsusb | grep -iE '03eb:6119|15d1:0000' | sed 's/^/         USB: /'
  lsusb | grep -qi '03eb:6119' || info "USB: T-frog ドライバ (03eb:6119) が見えません"
fi
if [ "$SIM" = 0 ]; then
  if [ -e /dev/ypspur ]; then
    ok "/dev/ypspur -> $(readlink -f /dev/ypspur)"
    [ -r /dev/ypspur ] && [ -w /dev/ypspur ] || ng "/dev/ypspur に読み書き権限がありません"
  else
    ng "/dev/ypspur がありません(電源・USB・udev ルールを確認)"
    info "ttyACM: $(ls /dev/ttyACM* 2>/dev/null | tr '\n' ' ')"
    finish
  fi
fi
if [ "$LIDAR" = 1 ]; then
  if [ -e /dev/urg ]; then ok "/dev/urg -> $(readlink -f /dev/urg)"
  else ng "/dev/urg がありません(LiDAR の USB / 5V 電源を確認)。--no-lidar で LiDAR を除外できます"; LIDAR=0; fi
fi

# ---------------------------------------------------------------------------
step "3. 起動 (bringup.launch.py)"
use_lidar=$([ "$LIDAR" = 1 ] && echo true || echo false)
use_sim=$([ "$SIM" = 1 ] && echo true || echo false)
setsid ros2 launch icart_mini_bringup bringup.launch.py \
  use_lidar:="$use_lidar" ypspur_sim:="$use_sim" > "$LAUNCH_LOG" 2>&1 &
LAUNCH_PID=$!
connected=0
for _ in $(seq 1 60); do
  grep -q "Connected to ypspur-coordinator" "$LAUNCH_LOG" && { connected=1; break; }
  kill -0 "$LAUNCH_PID" 2>/dev/null || break
  sleep 0.5
done
grep -aE "Vender|Vendor|Product|Firm|Protocol|Serial" "$LAUNCH_LOG" | sed 's/^/         /' | head -6
if [ "$connected" = 1 ]; then ok "icart_mini_driver が ypspur-coordinator に接続"
else ng "30 秒以内に接続できませんでした(下の launch ログを確認)"; finish; fi

# ---------------------------------------------------------------------------
step "4. トピック"
hz() { timeout 6 ros2 topic hz "$1" 2>/dev/null | awk '/average rate/{r=$3} END{print r+0}'; }
r=$(hz /odom); info "/odom: ${r} Hz"
awk -v r="$r" 'BEGIN{exit !(r>30)}' && ok "/odom (期待 約50 Hz)" || ng "/odom が遅い/出ていない"
if [ "$LIDAR" = 1 ]; then
  r=$(hz /scan); info "/scan: ${r} Hz"
  awk -v r="$r" 'BEGIN{exit !(r>7)}' && ok "/scan (期待 約10 Hz)" || ng "/scan が遅い/出ていない"
fi
timeout 5 ros2 run tf2_ros tf2_echo odom base_footprint 2>/dev/null | grep -q Translation \
  && ok "TF odom -> base_footprint" || ng "TF odom -> base_footprint が取れない"

# ---------------------------------------------------------------------------
step "5. 低速走行"
if [ "$MOTION" = 0 ]; then
  info "スキップ (--no-motion)"; finish
fi
if [ "$YES" = 0 ]; then
  echo
  echo "  !!! 車輪が回ります。車輪を床から浮かせてください。 !!!"
  echo "  (前進 0.1 m/s を 2 秒 → 左旋回 0.3 rad/s を 2 秒)"
  read -r -p "  車輪を浮かせたら y を入力して Enter: " ans < /dev/tty
  if [ "$ans" != "y" ]; then info "走行テストをスキップしました"; finish; fi
fi

snap() { python3 "$SCRIPT_DIR/odom_snapshot.py"; }
pub() { ros2 topic pub -w 1 --times 20 -r 10 /cmd_vel geometry_msgs/msg/Twist "$1" > /dev/null; }
# eval: 2 つのスナップショットから dx(前方) dyaw と、後の v w を出す
diffodom() {
  python3 - "$1" "$2" <<'PY'
import math, sys
a = list(map(float, sys.argv[1].split())); b = list(map(float, sys.argv[2].split()))
dx, dy = b[0]-a[0], b[1]-a[1]
fwd = dx*math.cos(a[2]) + dy*math.sin(a[2])
side = -dx*math.sin(a[2]) + dy*math.cos(a[2])
dyaw = math.atan2(math.sin(b[2]-a[2]), math.cos(b[2]-a[2]))
print(f"{fwd:.3f} {side:.3f} {dyaw:.3f} {b[3]:.3f} {b[4]:.3f}")
PY
}
check() { awk -v x="$1" "BEGIN{exit !($2)}"; }

s0=$(snap); pub "{linear: {x: 0.1}}"; sleep 1.5; s1=$(snap)
read -r fwd side dyaw v w <<< "$(diffodom "$s0" "$s1")"
info "前進: 前方 ${fwd} m, 横 ${side} m, 回転 ${dyaw} rad, 停止後 v=${v}"
check "$fwd" "x>0.1"  && ok "前進方向に進んだ (期待 約0.2 m)" \
  || { check "$fwd" "x<-0.1" && ng "後ろ向きに進んだ → モータの向き/パラメータを確認" || ng "ほとんど進まない(モータ電源・非常停止を確認)"; }
check "$dyaw" "x<0.15 && x>-0.15" && ok "前進中にほぼ曲がらない" || ng "前進で大きく回転した (左右の向き/RADIUS の符号を確認)"
check "$v" "x<0.02 && x>-0.02" && ok "指令終了後に停止 (cmd_vel タイムアウト)" || ng "指令終了後も止まらない"

s0=$(snap); pub "{angular: {z: 0.3}}"; sleep 1.5; s1=$(snap)
read -r fwd side dyaw v w <<< "$(diffodom "$s0" "$s1")"
info "左旋回: 回転 ${dyaw} rad, 前方 ${fwd} m, 停止後 w=${w}"
check "$dyaw" "x>0.3" && ok "左(反時計回り)に旋回した (期待 約0.6 rad)" \
  || { check "$dyaw" "x<-0.3" && ng "逆向き(右)に旋回 → 左右のモータ配線/パラメータを確認" || ng "ほとんど旋回しない"; }
check "$w" "x<0.05 && x>-0.05" && ok "指令終了後に停止" || ng "旋回が止まらない"

echo
info "目視でも確認: 前進時は左右の車輪が同じ向き(前へ)、左旋回時は右車輪が前・左車輪が後ろに回ったか"
finish
