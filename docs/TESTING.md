# 実機テスト手順書(Ubuntu 24.04 / 22.04)

新しい Ubuntu PC で i-Cart mini を動かすまでの手順です。**上から順に、グレーの枠をそのままコピーして端末に貼り付けて実行**してください。

> - 貼り付け先は **Ubuntu の「端末」(Terminal)** です。Windows の PowerShell ではありません。
> - 端末への貼り付けは `Ctrl + Shift + V` です。
> - `[sudo] password` と出たら、ログインパスワードを入力して Enter を押します(入力中の文字は表示されません)。

---

## 0. 準備するもの

- Ubuntu **24.04** または **22.04** の PC(インターネット接続あり、sudo 可)
- i-Cart mini 本体(バッテリー充電済み)
- USB ケーブル 2 本(モータドライバ用、LiDAR 用)
- 車輪を浮かせるための台や箱

Ubuntu のバージョン確認:

```bash
lsb_release -ds
```

| 表示 | 使われる ROS 2 |
|---|---|
| `Ubuntu 24.04.x LTS` | Jazzy(推奨) |
| `Ubuntu 22.04.x LTS` | Humble(2027 年 5 月でサポート終了) |
| それ以外 | 未対応。ここで止めて相談してください |

以降の手順はどちらでも同じです。

---

## 1. セットアップ(初回のみ・10〜20 分)

```bash
mkdir -p ~/icart_ws/src && cd ~/icart_ws/src && git clone https://github.com/Iruazu/icart_mini_ros2.git && ./icart_mini_ros2/setup.sh
```

最後に `==> 完了。` と表示されれば成功です。

**終わったら、一度ログアウトしてログインし直してください**(USB シリアルの権限を反映するため)。

<details>
<summary>2 回目以降・最新版に更新するとき</summary>

```bash
cd ~/icart_ws/src/icart_mini_ros2 && git pull && ./setup.sh
```

</details>

---

## 2. ロボットをつなぐ

1. i-Cart mini の電源を入れる
2. モータドライバと LiDAR の USB を PC につなぐ
3. **車輪を台に載せて、床から浮かせる**

確認:

```bash
ls -l /dev/ypspur /dev/urg
```

次のような 2 行が出れば OK です(`ttyACM` の番号は違っても構いません)。

```
lrwxrwxrwx 1 root root 7 ... /dev/urg -> ttyACM1
lrwxrwxrwx 1 root root 7 ... /dev/ypspur -> ttyACM0
```

---

## 3. 自動テスト(約 1 分)

```bash
~/icart_ws/src/icart_mini_ros2/scripts/hw_test.sh
```

途中で次のように聞かれます。**車輪が浮いていることを確認してから** `y` を入力して Enter を押してください。車輪が 2 秒前進方向に回り、2 秒旋回します。

```
  !!! 車輪が回ります。車輪を床から浮かせてください。 !!!
  車輪を浮かせたら y を入力して Enter:
```

テスト内容:

| # | 確認すること |
|---|---|
| 1 | Ubuntu 24.04 or 22.04 / ROS 2 / ビルド済み / 権限 |
| 2 | `/dev/ypspur`, `/dev/urg` がある |
| 3 | モータドライバに接続できる |
| 4 | `/odom` 約 50 Hz、`/scan` 約 10 Hz、TF |
| 5 | 前進・左旋回の向きが正しく、指令が止まったら停止する |

最後に `PASS: 14   NG: 0` のように表示されます。走行中は、**左右の車輪の回る向き**も目で見ておいてください。

- 前進: 左右とも前向きに回る
- 左旋回: 右の車輪が前、左の車輪が後ろに回る

**止めたいとき**: `Ctrl + C`(それでも止まらなければロボットの電源スイッチを切る)

<details>
<summary>オプション</summary>

```bash
# 車輪を回さない(接続とトピックだけ確認)
~/icart_ws/src/icart_mini_ros2/scripts/hw_test.sh --no-motion

# LiDAR をつないでいない
~/icart_ws/src/icart_mini_ros2/scripts/hw_test.sh --no-lidar

# ロボットなしで動作確認(シミュレーション)
~/icart_ws/src/icart_mini_ros2/scripts/hw_test.sh --sim --no-lidar
```

</details>

---

## 4. 結果を共有する

テスト結果はファイルに保存されています。次のコマンドで最新の結果を表示し、全部コピーして共有してください。

```bash
cat "$(ls -t ~/icart_hw_test_*[0-9].txt | head -1)"
```

---

## 5. 手動で動かす(テストが全部 OK になったら)

端末を 3 つ開き、それぞれで実行します。

**端末 1**: ロボット起動

```bash
ros2 launch icart_mini_bringup bringup.launch.py
```

**端末 2**: キーボードで操縦(最初は車輪を浮かせたまま試す)

```bash
ros2 run teleop_twist_keyboard teleop_twist_keyboard
```

`i` 前進 / `,` 後退 / `j` 左旋回 / `l` 右旋回 / `k` 停止。`z` を何回か押して速度を下げてから始めると安全です。
キー入力は**端末 2 を選択した状態**で行ってください。

**端末 3**: 可視化

```bash
rviz2
```

RViz で左下の `Add` → `By topic` → `/scan` の `LaserScan` を追加し、左上の `Fixed Frame` を `odom` にします。

---

## 困ったとき

| 症状 | 対処 |
|---|---|
| `/dev/ypspur` がない | 電源・USB を確認。`ls /dev/ttyACM*` で何か出るか確認 |
| `/dev/urg` がない | LiDAR の USB と **5V 電源**を確認 |
| `Permission denied` | ログアウトして再ログインしたか確認 |
| 「30 秒以内に接続できませんでした」 | 表示された launch ログを共有してください |
| 後ろ向きに進む / 逆に旋回する | パラメータの問題。結果を共有してください |
| `ros2: command not found` | 端末を開き直す。それでもだめなら `source ~/.bashrc` |

---

## (任意)古い PC からパラメータを回収する

古い PC で使っていた YP-Spur のパラメータファイルを探します。**古い PC の端末で**実行してください。

```bash
find / \( -name "*.param" -o -name "*icart*" \) -not -path "/proc/*" 2>/dev/null | grep -vE "/(proc|sys|usr/share)/" | head -30
```

見つかった `.param` ファイルの中身を共有してください(例: `cat ~/xxx/icart-mini.param`)。
このリポジトリの [`icart-mini.param`](../icart_mini_bringup/config/icart-mini.param) と比較します。
