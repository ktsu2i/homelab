# おうちKubernetes 全体設計

最終更新: 2026-12-26

## 方針

**ミニPC 1台でk3sを動かし、blogを配信する。** まずこの最小構成で完成させ、必要になったものだけを後から足す。

- 公開にはCloudflare Tunnelを使う。ルーターのポートは開けない。
- 設定はすべてこのリポジトリに残し、いつでも作り直せるようにする。
- blogは `main` にマージした後、stagingで確認してから本番に出す。
- Cloudflare Workersでの配信は、本番の切り替えが安定したらやめる。
- 手持ちのRaspberry Pi 3 B+は、当面使わない。

blogの配信設定と移行手順は [blog.md](./blog.md)、ミニPCの作業手順は [setup.md](../guide/setup.md)、Fluxの導入手順は [flux.md](../guide/flux.md) に分けた。

## 構成

```mermaid
flowchart LR
  U[閲覧者] --> CF[Cloudflare]
  CF <-->|Tunnel| T
  subgraph M[ミニPC / Debian / k3s]
    T[cloudflared] --> P[blog 本番 / ktsu2i.dev]
    T --> S[blog staging / staging.ktsu2i.dev]
  end
  G[GHCR] -->|イメージ取得| M
```

クラスタで動かすアプリは、blog、cloudflared、Vaultwardenの3つだけにする。Vaultwardenは公開せず、Tailscale経由で自分だけが使う。ほかに、デプロイ用のFluxが常駐する。blogは本番用とstaging用を、名前空間を分けて動かす。stagingはCloudflare Accessで自分だけに見せる。

## ハードウェア

| 項目 | 内容 |
| --- | --- |
| 機種 | HP EliteDesk 800 G6 DM（中古、2026-12-24購入、3年保証） |
| CPU | Core i3-10100T（4コア8スレッド） |
| RAM | DDR4 16GB（2スロット、最大64GB） |
| ストレージ | M.2 SSD 256GB |
| ネットワーク | 有線LANを使う |

k3s serverの公式の最小要件は2コア・RAM 2GBなので、余裕がある。

## 技術選定

| 領域 | 採用 | 理由 |
| --- | --- | --- |
| OS | Debian安定版（デスクトップなし） | 変化が少なく、放置に強い |
| Kubernetes | k3s（stableチャネル、版は固定） | 1台でも軽く動き、後からノードを足せる |
| データストア | SQLite（k3sの標準） | 1台なら十分。後から組み込みetcdに変換できる |
| 外部公開 | Cloudflare Tunnel | ポート開放も固定IPも不要。`ktsu2i.dev` は既にCloudflareにある |
| 外からの管理 | Tailscale | ポートを開けずに、外出先からSSHと `kubectl` を使える |
| blogの配信 | nginx | 静的ファイルを配るだけなので十分 |
| イメージの置き場 | GHCR | GitHub Actionsから追加のパスワードなしで送れる |
| デプロイ | Flux | `main` の内容を自動で反映する。クラスタからGitを見に行くので、APIを外に開けずに済む |
| シークレット | `kubectl` で手動作成 | Tunnelのトークンと、Vaultwardenのバックアップ用だけ |

## k3sの設定

`/etc/rancher/k3s/config.yaml` を、k3sを入れる前に置く。

```yaml
disable:
  - traefik
  - servicelb
secrets-encryption: true
tls-san:
  - homelab.local
```

- cloudflaredからblogへ直接つなぐので、Traefikとservicelbは使わない。
- `tls-san` は、Macから `homelab.local` という名前でつなぐため。IPアドレスが変わっても使える。
- Tailscaleでは `homelab` という名前でつなぐ。kubeconfigの `tls-server-name` を `homelab.local` にして証明書を確認するので、`tls-san` には足さない。
- 版は v1.37.4+k3s1（執筆時点のstable）に固定する。
- 実際のファイルは [nodes/homelab/config.yaml](../../nodes/homelab/config.yaml)。

## ネットワークとセキュリティ

- 有線でつなぎ、ルーターのDHCP予約でIPアドレスを固定する。
- 家のLANは、k3sが内部で使う `10.42.0.0/16` と `10.43.0.0/16` に重ならないようにする。
- LANとTailscaleから使うのは、SSH（TCP 22）とKubernetes API（TCP 6443）だけ。**どちらもインターネットには開けない。**
- TailscaleはミニPCのOSに直接入れる。k3sが止まっていても、外からSSHで直せるようにするため。
- ミニPCのTailscaleのキー期限は無効にする。外出中に期限が切れると、つながらなくなるため。
- cloudflaredは、外向きのポート7844（TCP/UDP）でCloudflareにつなぐ。
- NetworkPolicyで、cloudflaredから家のLANとTailscaleへの通信を遮断する。
- SSHは鍵認証だけにする。
- Debianのセキュリティ更新は自動で適用する。

## リポジトリ構成

```text
homelab/
├── docs/
│   ├── design/      # 設計と、その理由
│   ├── guide/       # 作業手順
│   └── study/       # Kubernetesの教材
├── apps/
│   ├── blog/
│   │   ├── base/        # 共通のDeployment、Service、NetworkPolicy
│   │   ├── staging/     # stagingの名前空間、イメージのタグ、バナー
│   │   └── production/  # 本番の名前空間とイメージのタグ
│   ├── cloudflared/     # Namespace、Deployment、NetworkPolicy
│   └── vaultwarden/     # 本体、毎日のバックアップ、手で動かす復元用のJob
├── clusters/
│   └── homelab/       # Fluxに何を反映させるか
└── nodes/             # k3sのconfig.yaml
```

Dockerfileとイメージのビルドはblogリポジトリに置く。

## 障害と復旧

ミニPC、家の回線、電源のどれかが止まれば、blogも止まる。1台構成なので、これは受け入れる。

- 停電の後に自動で起動するよう、BIOSの電源復帰の設定を有効にする。
- 本番の切り替えから約1か月は、Workersを切り戻し先として残す。その後は廃止し、停止中は復旧を待つ。
- blogはデータを持たない。壊れたら、OSとk3sを入れ直してGitの設定を適用し、Tunnelのトークンを登録し直す。
- Vaultwardenは消えて困るデータを持つ。R2のバックアップから[復元する](../guide/vaultwarden.md#復元する)。
- トークンはパスワードマネージャーにも控える。

## 進め方

| 段階 | やること | 完了条件 |
| --- | --- | --- |
| 1. 受け取り確認 | OSを入れ替える前に、WindowsのままRAM、SSD、有線LAN、動作の安定を見る。保証の条件も確認する | 不具合がない |
| 2. 土台 | Debianとk3sを入れ、IPアドレスを固定する | Macから `kubectl get nodes` で `Ready` と出る |
| 3. ステージング | blogとcloudflaredを動かす | `staging.ktsu2i.dev` で表示できる |
| 4. 本番切り替え | `ktsu2i.dev` をTunnelに向ける | 自宅から配信され、切り戻し手順も確認した |
| 5. Workersの廃止 | 約1か月安定したら、Workerと関連する設定を消す | Workersなしで運用できている |

## 後から足すもの

きっかけが来るまで入れない。

| きっかけ | 足すもの |
| --- | --- |
| 公開するアプリが2つ以上になった | Traefik（アクセスの振り分け） |
| シークレットが増えた | SOPS + age（暗号化してGitに置く） |
| 消えて困るデータを持った | クラスタの外へのバックアップと、復元の確認 |
| 2台目のノードが欲しくなった | Raspberry Pi 3 B+をagentとして追加、またはミニPCを追加 |
| 1台の故障で止めたくない | ミニPCを計3台にし、データストアを組み込みetcdにする |

Pi 3 B+はRAMが1GBで、k3s serverの最小要件（2GB）に届かない。agentの最小要件（512MB）は満たすので、使うならワーカーにする。

### スマートホーム

- 同じミニPCに、Home Assistantのコンテナを載せるのが第一候補。
- 「アプリ」（旧アドオン）を使いたい場合や、k3sの不調から切り離したい場合は、Home Assistant OSを専用機かVMで動かす。
- blog用のTunnelでは公開しない。外からはTailscale経由で使う。
- 照明や鍵は、クラスタが止まっても手で操作できる製品を選ぶ。

### パスワードマネージャー（Vaultwarden）

- 手順は [vaultwarden.md](../guide/vaultwarden.md)。まずテスト用のデータで試し、本家Bitwardenとしばらく併用してから移行する。
- blog用のTunnelでは公開しない。Tailscale経由だけで使い、HTTPSは `tailscale serve` で用意する。
- データは標準のSQLiteをk3sの永続ボリュームに置く。レプリカは1つにする。
- 毎日、resticで暗号化したバックアップをR2に送る。移行の前に、復元できることを確認する。
- 新規登録は無効にしておき、自分のアカウントを作る間だけ開ける。
- Tunnelのトークンやバックアップの復号鍵など、復旧に必要な情報はVaultwardenの外にも控える。

### ローカルLLM

- まず手元のMac（M4 Pro、24GB）で試す。
- 常時動かしたくなったら、GPU付きの専用機を足す。LLMのためにミニPCのRAMは増やさない。

## 採用しなかったもの

| 候補 | 理由 |
| --- | --- |
| Arch Linux | 常に更新が必要で、アプリをコンテナで動かすこの用途では利点が小さい |
| Talos Linux | SSHがなくk3sも使わない。Kubernetesに慣れてから検討する |
| NixOS | 設定をGitで管理できる点は方針に合うが、1台では利点が小さく、Kubernetesと同時に学ぶ負担が大きい。台数が増えるか、Nixを学びたくなったら再検討する |
| Proxmox | 最初の1台には構成が複雑になる |
| OpenResty | Luaで処理を挟む必要がない |
| Argo CD | Web画面は便利だが、アプリが数個の1台構成には重い |

## 参考資料

- [K3s: Requirements](https://docs.k3s.io/installation/requirements)
- [K3s: Packaged Components](https://docs.k3s.io/installation/packaged-components)
- [K3s: High Availability Embedded etcd](https://docs.k3s.io/datastore/ha-embedded)
- [Cloudflare Tunnel: Kubernetes](https://developers.cloudflare.com/tunnel/deployment-guides/kubernetes/)
- [Cloudflare Tunnel: Firewall](https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/configure-tunnels/tunnel-with-firewall/)
- [Tailscale: Key expiry](https://tailscale.com/docs/features/access-control/key-expiry)
