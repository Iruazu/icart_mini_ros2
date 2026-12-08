#!/usr/bin/env bash
# i-Cart mini ROS 2 environment setup.
#   Ubuntu 24.04 -> ROS 2 Jazzy (推奨, 2029-05 まで)
#   Ubuntu 22.04 -> ROS 2 Humble (2027-05 まで)
#
#   mkdir -p ~/icart_ws/src && cd ~/icart_ws/src
#   git clone https://github.com/Iruazu/icart_mini_ros2.git
#   ./icart_mini_ros2/setup.sh
#
# Options:
#   --no-udev     udev ルールを入れない(CI / コンテナ用)
#   --no-desktop  ros-jazzy-desktop ではなく ros-base を入れる(RViz なし)
set -euo pipefail

INSTALL_UDEV=1
ROS_META=desktop
for a in "$@"; do
  case "$a" in
    --no-udev) INSTALL_UDEV=0 ;;
    --no-desktop) ROS_META=ros-base ;;
    *) echo "unknown option: $a" >&2; exit 1 ;;
  esac
done

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC_DIR="$(dirname "$REPO_DIR")"
WS_DIR="$(dirname "$SRC_DIR")"
log() { printf '\n\033[1;32m==> %s\033[0m\n' "$*"; }

if [ "$(basename "$SRC_DIR")" != "src" ]; then
  echo "このリポジトリを <workspace>/src/ の下に clone してください (例: ~/icart_ws/src/icart_mini_ros2)" >&2
  exit 1
fi
. /etc/os-release
case "${VERSION_ID}" in
  24.04) ROS_DISTRO=jazzy ;;
  22.04) ROS_DISTRO=humble
         echo "注意: Ubuntu 22.04 なので ROS 2 Humble を使います(サポートは 2027-05 まで)。" >&2 ;;
  *) echo "未対応の OS です: ${PRETTY_NAME}(Ubuntu 24.04 または 22.04 が必要)" >&2; exit 1 ;;
esac
log "Ubuntu ${VERSION_ID} → ROS 2 ${ROS_DISTRO}"

SUDO=""; [ "$(id -u)" -ne 0 ] && SUDO="sudo"

# ---- 1. ROS 2 Jazzy ---------------------------------------------------------
if [ ! -f "/opt/ros/${ROS_DISTRO}/setup.bash" ]; then
  log "ROS 2 ${ROS_DISTRO} をインストール"
  $SUDO apt-get update
  $SUDO apt-get install -y software-properties-common curl locales
  $SUDO locale-gen en_US en_US.UTF-8
  $SUDO add-apt-repository -y universe
  ver=$(curl -fsSL https://api.github.com/repos/ros-infrastructure/ros-apt-source/releases/latest \
        | grep -F '"tag_name"' | awk -F'"' '{print $4}')
  curl -fsSL -o /tmp/ros2-apt-source.deb \
    "https://github.com/ros-infrastructure/ros-apt-source/releases/download/${ver}/ros2-apt-source_${ver}.${VERSION_CODENAME}_all.deb"
  $SUDO dpkg -i /tmp/ros2-apt-source.deb
  $SUDO apt-get update
  $SUDO apt-get install -y "ros-${ROS_DISTRO}-${ROS_META}"
else
  log "ROS 2 ${ROS_DISTRO} はインストール済み"
fi

# ---- 2. ビルドツール ----------------------------------------------------------
log "ビルドツールをインストール"
$SUDO apt-get install -y python3-colcon-common-extensions python3-rosdep python3-vcstool \
  build-essential git libreadline-dev

# ---- 3. ソース依存 (YP-Spur) --------------------------------------------------
log "ソース依存を取得 (dependencies.repos)"
vcs import --skip-existing "$SRC_DIR" < "$REPO_DIR/dependencies.repos"

# ---- 4. rosdep ---------------------------------------------------------------
log "rosdep で依存パッケージをインストール"
[ -f /etc/ros/rosdep/sources.list.d/20-default.list ] || $SUDO rosdep init
rosdep update --rosdistro "$ROS_DISTRO"
# ypspur の package.xml は ROS 1 の catkin を exec_depend に持つので除外
rosdep install --from-paths "$SRC_DIR" --ignore-src -y --rosdistro "$ROS_DISTRO" \
  --skip-keys "catkin libreadline"

# ---- 5. udev / 権限 -----------------------------------------------------------
if [ "$INSTALL_UDEV" = 1 ]; then
  log "udev ルールをインストール (/dev/ypspur, /dev/urg)"
  $SUDO cp "$REPO_DIR/udev/99-icart-mini.rules" /etc/udev/rules.d/
  $SUDO udevadm control --reload-rules || true
  $SUDO udevadm trigger || true
  if ! id -nG "$USER" | grep -qw dialout; then
    $SUDO usermod -aG dialout "$USER"
    echo "dialout グループに追加しました。反映には再ログインが必要です。"
  fi
fi

# ---- 6. ビルド ----------------------------------------------------------------
log "colcon build"
set +u; . "/opt/ros/${ROS_DISTRO}/setup.bash"; set -u
cd "$WS_DIR"
colcon build --symlink-install --cmake-args -DCMAKE_BUILD_TYPE=Release

# ---- 7. bashrc ---------------------------------------------------------------
line="source ${WS_DIR}/install/setup.bash"
if [ -n "${HOME:-}" ] && ! grep -qxF "$line" "$HOME/.bashrc" 2>/dev/null; then
  { echo "source /opt/ros/${ROS_DISTRO}/setup.bash"; echo "$line"; } >> "$HOME/.bashrc"
  log "~/.bashrc に source 行を追加しました"
fi

log "完了。新しいターミナルで: ros2 launch icart_mini_bringup bringup.launch.py"
