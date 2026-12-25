# セットアップ手順

ミニPCにDebianとk3sを入れ、`staging.ktsu2i.dev` でblogを表示するまでの手順。設計は [architecture.md](../design/architecture.md) と [blog.md](../design/blog.md) を参照。

- `<user>` は、Debianのインストール中に作るユーザー名に置き換える。
- 「Mac」はリポジトリの直下で、「ミニPC」はSSHでつないだ先で実行する。

## 0. 受け取り確認（出発前）

Windowsのまま確認する。問題があれば、OSを消す前に店へ連絡する。

- [ ] メモリ16GB、SSD 256GBと表示される
- [ ] 有線LANでネットにつながる
- [ ] 30分ほど使い、異音や突然の再起動がない
- [ ] OSを入れ替えても保証が有効か、店の条件を確認した

## 1. インストール用USBを作る（Mac）

1. [Debianの公式サイト](https://www.debian.org/distrib/netinst)から、**amd64** のnetinstイメージを取得する（2026-12-24時点は `debian-13.8.0-amd64-netinst.iso`）。
2. `shasum -a 256 <isoファイル>` の結果が、配布元の `SHA256SUMS` と同じか確認する。
3. balenaEtcherなどでUSBメモリに書き込む。**USBメモリの中身は消える。**

持ち物: ミニPC、ACアダプター、キーボード、LANケーブル、HDMIケーブル、USBメモリ、Mac。

## 2. Debianを入れる

1. ミニPCを有線LAN、モニター、キーボードにつなぐ。
2. 電源を入れてF10でBIOSを開き、停電から復帰したときに自動で起動する設定（After Power Lossなど）を有効にする。
3. F9の起動メニューからUSBメモリを選ぶ。
4. 次の点に気をつけて進める。**内蔵SSDのWindowsは消える。**

| 項目 | 設定 |
| --- | --- |
| ホスト名 | `homelab` |
| rootのパスワード | **空のまま**進める（作ったユーザーで `sudo` が使えるようになる） |
| ディスク | 内蔵SSD全体を使う |
| ソフトウェアの選択 | 「SSHサーバー」と「標準システムユーティリティ」だけ。デスクトップ環境は外す |

終わったらUSBメモリを抜いて起動し、ログインして `ip -4 addr` でIPアドレスを調べる。

## 3. SSHと基本設定

Mac（鍵がなければ、先に `ssh-keygen -t ed25519` で作る）:

```sh
ssh-copy-id <user>@<IPアドレス>
ssh <user>@<IPアドレス>
```

ミニPC:

```sh
sudo apt update && sudo apt full-upgrade -y
sudo apt install -y curl avahi-daemon unattended-upgrades
sudo dpkg-reconfigure -plow unattended-upgrades   # 「はい」を選ぶ
```

`avahi-daemon` を入れると、同じLANのMacから `homelab.local` でつながる。**場所が変わってIPアドレスが変わっても、同じ名前で使える。**

Macから `ssh <user>@homelab.local` でパスワードなしで入れることを確かめてから、パスワードでのログインを止める。

```sh
echo 'PasswordAuthentication no' | sudo tee /etc/ssh/sshd_config.d/10-homelab.conf
sudo sshd -t && sudo systemctl reload ssh
```

今の接続は閉じずに、別のターミナルからもう一度つながるか確認する。

## 4. k3sを入れる

Mac:

```sh
scp nodes/homelab/config.yaml <user>@homelab.local:/tmp/config.yaml
```

ミニPC:

```sh
sudo install -D -m 600 /tmp/config.yaml /etc/rancher/k3s/config.yaml
curl -sfL https://get.k3s.io | INSTALL_K3S_VERSION=v1.37.4+k3s1 sh -
sudo k3s kubectl get nodes   # Ready になるまで待つ
sudo install -m 600 -o "$USER" /etc/rancher/k3s/k3s.yaml ~/k3s.yaml
```

Mac:

```sh
mkdir -p ~/.kube
scp <user>@homelab.local:k3s.yaml ~/.kube/homelab.yaml
ssh <user>@homelab.local rm k3s.yaml
sed -i '' 's/127.0.0.1/homelab.local/' ~/.kube/homelab.yaml
chmod 600 ~/.kube/homelab.yaml
export KUBECONFIG=~/.kube/homelab.yaml
kubectl get nodes
```

`homelab.yaml` はクラスタの管理者権限を持つ。**Gitに入れない。** 以降の `kubectl` は、`KUBECONFIG` を設定したターミナルで実行する。

## 5. stagingのblogを動かす（Mac）

```sh
kubectl apply -k apps/blog/staging
kubectl -n blog-staging rollout status deploy/blog
kubectl -n blog-staging port-forward svc/blog 8080:80
```

`http://localhost:8080` でblogが見えれば成功。Ctrl+Cで止める。

## 6. インターネットから見えるようにする

**先に、見られる人を制限する。** 順番を逆にすると、設定するまで誰でも見られる。

1. Cloudflareのダッシュボードで、Accessのアプリケーションを `staging.ktsu2i.dev` に作り、自分のメールアドレスだけを許可する。
2. Tunnelを `homelab` という名前で作り、トークン（`eyJ` で始まる文字列）だけをコピーする。パスワードマネージャーにも保存する。
3. Macで登録する。トークンはクリップボードから直接渡し、ファイルや履歴に残さない。

   ```sh
   kubectl apply -f apps/cloudflared/namespace.yaml
   pbpaste | tr -d '\n' | kubectl -n cloudflared create secret generic tunnel-token --from-file=token=/dev/stdin
   kubectl apply -k apps/cloudflared
   kubectl -n cloudflared rollout status deploy/cloudflared
   ```

4. Tunnelに公開ホスト名 `staging.ktsu2i.dev` を追加し、転送先を `http://blog.blog-staging.svc.cluster.local:80` にする。
5. `https://staging.ktsu2i.dev` を開く。ログインを求められ、その後blogが表示されれば完成。シークレットウィンドウでも、ログインを求められることを確かめる。

この手順では `ktsu2i.dev` には触らない。本番はWorkersのまま動く。

## 7. 数日動かして確かめる

[本番に切り替える条件](../design/blog.md#本番に切り替える条件)を確認する。

- 再起動: ミニPCで `sudo reboot` し、何もしなくてもstagingが戻るか見る。
- 更新: [リリースの流れ](../design/blog.md#リリースの流れ)に沿って、新しい版をstagingに反映する。

## 8. 自宅に戻ったら

1. ミニPCで `sudo poweroff` し、電源が切れてから運ぶ。
2. 自宅で有線LANと電源につなぐ。Tunnelは自動で復帰する見込み。
3. ルーターのDHCP予約でIPアドレスを固定する。
4. `kubectl get nodes` とstagingの表示を確認する。
5. 問題がなければ[本番の切り替え](../design/blog.md#本番の切り替え)に進む。

## 9. 外から管理できるようにする（Tailscale）

同じLANにいなくても、MacからSSHと `kubectl` を使えるようにする。4章まで終わっていればいつでもできる。**ミニPCを置いて出かけるなら、出発前に済ませる。**

1. ミニPCに入れる。表示されたURLをブラウザで開いてログインする。

   ```sh
   curl -fsSL https://tailscale.com/install.sh | sh
   sudo tailscale up
   ```

2. Macに入れる。アプリを起動してVPNの許可を出し、**同じアカウント**でログインする。

   ```sh
   brew install --cask tailscale-app
   ```

3. [管理画面](https://login.tailscale.com/admin/machines)で `homelab` のメニューを開き、**Disable key expiry** を選ぶ。
4. Macで `kubectl` の接続先を変える。証明書は `homelab.local` の名前で確認するので、k3sの設定は変えなくてよい。

   ```sh
   export KUBECONFIG=~/.kube/homelab.yaml
   kubectl config set-cluster default --server=https://homelab:6443 --tls-server-name=homelab.local
   ```

5. Macをスマホのテザリングにつなぎ、Tailscaleをオンにして、外からつながるか確かめる。

   ```sh
   ssh <user>@homelab true   # 初回はホスト鍵の確認が出る
   kubectl get nodes         # Ready ならよい
   ```

以降の `kubectl` は、自宅でもMacのTailscaleをオンにして使う。出かける前に、ミニPCの電源と有線LAN、停電から復帰したときに自動で起動する設定（2章）も確かめる。

## 困ったとき

| 症状 | 見るところ |
| --- | --- |
| `homelab.local` につながらない | MacとミニPCが同じルーターにつながっているか。ミニPCで `ip -4 addr` を見て、IPアドレスで試す |
| `homelab` につながらない | MacのTailscaleがオンか。`homelab` が[管理画面](https://login.tailscale.com/admin/machines)でオンラインか。自宅なら `homelab.local` でSSHを試す |
| `kubectl` で `k3s.yaml: permission denied` と出る | ミニPCの中で実行している。`exit` で抜けて、Macで実行する |
| ノードが `Ready` にならない | ミニPCで `sudo journalctl -u k3s -n 100` |
| Podが動かない | `kubectl -n <名前空間> describe pod` と `kubectl -n <名前空間> logs deploy/<名前>` |
| cloudflaredが `CreateContainerConfigError` | Secretの `tunnel-token` が登録されているか |
| stagingが502などになる | Tunnelの転送先のURLと、blogのPodが `Ready` か |

## 参考資料

- [K3s: Quick-Start Guide](https://docs.k3s.io/quick-start)
- [Cloudflare Tunnel: Kubernetes](https://developers.cloudflare.com/tunnel/deployment-guides/kubernetes/)
- [Tailscale: Install on Linux](https://tailscale.com/docs/install/linux)
