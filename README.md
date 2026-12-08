# icart_mini_ros2

[i-Cart mini](https://t-frog.com/products/icart_mini/) を **Ubuntu 24.04 + ROS 2 Jazzy**(推奨)または **Ubuntu 22.04 + ROS 2 Humble** で動かすためのパッケージ群です。

| Ubuntu | ROS 2 | サポート期限 | |
|---|---|---|---|
| 24.04 | Jazzy | 2029-05 | 推奨 |
| 22.04 | Humble | 2027-05 | 既存 PC 向け。期限が近いので 24.04 への移行を推奨 |

`setup.sh` が OS を見て自動で選びます。どちらも CI でビルドとシミュレーションテストを確認しています。
新しい PC でも `setup.sh` 1 本で同じ環境を再現できることを目標にしています。

## 対応ハードウェア(実機で確認した構成)

| 部品 | 型番 / 情報 | 接続 |
|---|---|---|
| モータドライバ | T-frog Motor Driver rev.5 (TF-2MD3 系), FW `98d3cea`, `YPP:06:00` | USB CDC (`03eb:6119`) → `/dev/ypspur` |
| LiDAR | Hokuyo URG-04LX (Classic-URG), FW 3.4.03, SCIP 2.0 | USB CDC (`15d1:0000`) → `/dev/urg` |

どちらも Linux 標準の `cdc_acm` ドライバで認識されます(追加ドライバ不要)。
URG-04LX は USB バスパワーでは動かないので、別途 5V 電源が必要です。

## パッケージ構成

| パッケージ | 内容 |
|---|---|
| `icart_mini_driver` | YP-Spur ⇔ ROS 2 ブリッジノード(`cmd_vel` → 走行、`odom` / TF / `joint_states` 配信) |
| `icart_mini_bringup` | launch、YP-Spur パラメータ (`icart-mini.param`)、LiDAR 設定 |
| `udev/` | デバイス名固定ルール |
| `dependencies.repos` | ソースからビルドする依存 (YP-Spur 1.23.4) |

`urg_node` などは apt のバイナリ (`ros-jazzy-urg-node`) を rosdep で入れます。

> **初めての人へ: [実機テスト手順書 (docs/TESTING.md)](docs/TESTING.md)** をコピペしながら進めてください。

## セットアップ(Ubuntu 24.04 / 22.04)

```bash
mkdir -p ~/icart_ws/src && cd ~/icart_ws/src
git clone https://github.com/Iruazu/icart_mini_ros2.git
./icart_mini_ros2/setup.sh
```

`setup.sh` がやること: ROS 2 (Jazzy / Humble) インストール → colcon / rosdep / vcstool → YP-Spur 取得 → rosdep → udev ルール + `dialout` 追加 → `colcon build` → `~/.bashrc` に source 追記。
何度実行しても安全です(済んでいる手順はスキップ)。初回は再ログインしてください(`dialout` 反映のため)。

## 使い方

> **初めて動かすときは車輪を浮かせてください。**

```bash
# 端末1: 走行系 + LiDAR
ros2 launch icart_mini_bringup bringup.launch.py

# 端末2: キーボード操縦
ros2 run teleop_twist_keyboard teleop_twist_keyboard

# 端末3: 可視化 (Fixed Frame = odom, LaserScan /scan を追加)
rviz2
```

launch 引数:

| 引数 | 既定値 | 説明 |
|---|---|---|
| `ypspur_device` | `/dev/ypspur` | モータドライバのデバイス |
| `ypspur_param` | `config/icart-mini.param` | YP-Spur パラメータファイル |
| `use_lidar` | `true` | LiDAR を起動するか |
| `urg_port` | `/dev/urg` | LiDAR のデバイス |
| `laser_x`, `laser_z` | `0.0`, `0.2` | LiDAR 取り付け位置 [m](**要実測**) |
| `ypspur_sim` | `false` | `true` でロボットなし (`ypspur-coordinator --without-device`) |

自動テスト: `scripts/hw_test.sh`(環境・デバイス・トピック・低速走行を確認し、結果を `~/icart_hw_test_*.txt` に保存)

### 安全装置

- `cmd_vel` が `cmd_vel_timeout`(既定 0.5 秒)途絶えると停止します。
- 速度上限は `config/driver.yaml` で控えめ(0.5 m/s, 1.5 rad/s)にしています。

## トピック

| 方向 | トピック | 型 |
|---|---|---|
| sub | `/cmd_vel` | `geometry_msgs/Twist` |
| pub | `/odom` | `nav_msgs/Odometry` |
| pub | `/joint_states` | `sensor_msgs/JointState` |
| pub | `/scan` | `sensor_msgs/LaserScan` |
| tf | `odom → base_footprint → laser` | |

## Windows (WSL2) で開発する場合

USB 機器を [usbipd-win](https://github.com/dorssel/usbipd-win) で WSL に渡します(管理者 PowerShell):

```powershell
usbipd list
usbipd bind --busid <BUSID>     # 初回のみ
usbipd attach --wsl --busid <BUSID>
```

> **注意: T-frog モータドライバ (rev.5, `03eb:6119`) は WSL では使えません。**
> `usbipd attach` の途中でデバイスが PC から切断され、コマンドが終わらなくなります(`--auto-attach` でも同じ)。
> LiDAR (URG-04LX) は WSL でも問題なく動きます。走行系のテストは Ubuntu を直接起動した PC で行ってください。
> 止まった場合は PowerShell ウィンドウを閉じ、USB を挿し直してください。Windows 側で COM ポートとして使い直すには `usbipd unbind --busid <BUSID>` を実行します。

## トラブルシューティング

- `Cannot connect to ypspur-coordinator`: coordinator のログを確認。`/dev/ypspur` が無ければ `ls -l /dev/ttyACM*` と udev ルールを確認。
- LiDAR が `/dev/ttyACM*` で開けない: `dialout` グループ反映(再ログイン)を確認。
- 機体の挙動がおかしい: `icart-mini.param` が機体と合っているか確認(旧 PC で使っていたファイルと比較)。

## クレジット

- `icart-mini.param` の値は [open-rdc/orne_navigation](https://github.com/open-rdc/orne_navigation) (BSD-2-Clause) の `icart-mini.param` に基づきます。
- [YP-Spur](https://github.com/openspur/yp-spur) (MIT), [urg_node](https://github.com/ros-drivers/urg_node) を利用しています。

## License

BSD-3-Clause
