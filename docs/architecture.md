# おうちKubernetes 全体設計

最終更新: 2026-12-24

## 結論

- **Raspberry Pi 3 B+（RAM 1GB）は、k3sのserver（コントロールプレーン）には足りない。** 公式の最小要件は2GB。
- agent（ワーカー）の最小要件は512MBなので、**ミニPCを足した後もワーカーとして使える。**
- 進め方は次のとおり。
  1. まずPi 1台で検証環境を作り、ステージング用のURLでblogを動かす。
  2. ミニPC（HP EliteDesk 800 G6 DM、RAM 16GB）を1台買い、そちらをserverにする。Piはagentに回す。
  3. 本番の `ktsu2i.dev` は、原則としてミニPCを入れてから切り替える。
- 公開にはCloudflare Tunnelを使う。ルーターのポートは開けない。
- ローカルLLMはミニPCに載せない。当面は手元のMacで試し、必要になったら専用機を足す。

blogの構成と移行手順は [blog.md](./blog.md) に分けた。

## Raspberry Pi 3 B+で足りるか

| 項目 | Pi 3 B+ | k3s server | k3s agent |
| --- | --- | --- | --- |
| CPU | 4コア 1.4GHz（64bit） | 最小2コア: 満たす | 最小1コア: 満たす |
| RAM | 1GB | 最小2GB: **足りない** | 最小512MB: 満たす |
| ストレージ | microSD / USB 2.0 | SSD推奨 | SSD推奨 |
| ネットワーク | 有線は最大300Mbps（USB 2.0経由） | blog用途なら十分 | blog用途なら十分 |

最小要件には、上で動かすアプリの分は含まれない。

公式の計測値（Pi 4、k3s v1.26.5、標準コンポーネントをすべて有効）は次のとおり。

| 構成 | RAM使用量 |
| --- | --- |
| server（SQLite、アプリなし） | 1215MB |
| server（SQLite、監視などのアプリあり） | 1588MB |
| agent | 268MB |

標準コンポーネントを外せば使用量は減るが、1GBに収まることを示す公式の数値はない。Pi 3での動作報告はあるものの、メモリをほぼ使い切ったという例もある。**動く可能性はあるが、本番を任せる前提にはしない。**

blog自体は軽い。ビルド済みの `dist` は2.8MBで、手元のMacのDockerでnginxから配信したときのメモリは約14MBだった。足りないのはblogの分ではなく、k3s serverの分である。

### 買い足すもの

| 優先度 | 物 | 目安 | 理由 |
| --- | --- | --- | --- |
| 高 | ミニPC 1台 | HP EliteDesk 800 G6 DM（下記） | server兼メインのノード。スマートホームもここに載せる |
| 中 | Pi用のUSB SSD | 小容量で可 | microSDの書き込み負荷を避ける。3 B+はUSBから起動できる |
| 低 | ミニPC 2台 | 1台目と同等 | serverを3台にして、1台の故障に耐える構成にする場合のみ |

いま買うなら、PiのSSDよりミニPCを優先する。

### ミニPCの選定

**HP EliteDesk 800 G6 DMの中古を購入した（2026-12-24）。**

| 項目 | 必須条件 | 購入した品 |
| --- | --- | --- |
| CPU | Intel第8世代以降のCore i3/i5、N100/N150、またはRyzen 3000番台以降 | Core i3-10100T（4コア8スレッド） |
| RAM | 16GB | DDR4 16GB（2スロット、最大64GB） |
| ストレージ | SSD 256GB以上 | M.2 SSD 256GB |
| 有線LAN | 1GbE | あり（無線LANも内蔵） |
| 映像出力 | 初期設定で使えればよい | HDMI×1、DisplayPort×2 |
| 状態 | 動作確認済み、保証か返品対応あり、ACアダプター付き | 3年保証、状態ランク「特選」。ACアダプター、キーボード、マウス付き |
| 価格 | 4万円前後 | 39,600円（購入前に見た一覧の価格） |

選んだ理由は次のとおり。

- 16GB・保証付き・在庫ありの条件で、比べた機種の中では安かった。同じ機種の「標準」は37,400円だったが、状態のよい「特選」を選んだ。
- SSD用のM.2スロットが2つあり、後からデータ用のSSDを足せる。
- 待機電力は、同じ機種のi5モデルで約11〜12Wという計測例がある。

比較した候補:

| 候補 | 見送った理由 |
| --- | --- |
| Raspberry Pi 5 | 8GB版でも36,300円で、SSDや電源が別に要る |
| Dell OptiPlex 3080 Micro（16GB、38,500円） | 性能は十分だが、価格がほぼ同じで、M.2スロットが1つ |
| Dell OptiPlex 3070 Micro | 見つけた保証付きの品（31,980〜34,800円）は在庫切れ |
| Lenovo ThinkCentre M720q | 安い例はあるが、保証付きの国内在庫を見つけられなかった |
| GMKtec NucBox G3 Plus（新品、N150） | 省電力だが、72,800円に値上がりしている |

価格は2026年12月に調べたもの。メモリの高騰で変わりやすい。

届いたら、OSを入れ替える前にWindowsのまま、RAMとSSDの容量、有線LAN、動作の安定を確認する。OSの入れ替えが保証に影響しないかも、店の条件を見ておく。

## 構成の変化

### フェーズ1: Pi 1台で検証

```mermaid
flowchart LR
  U[閲覧者] --> CF[Cloudflare]
  CF <-->|Tunnel| T[cloudflared]
  subgraph Pi[Pi 3 B+ / k3s server]
    T --> B[blog / nginx]
  end
```

### フェーズ2: ミニPCを追加し、本番を切り替え

```mermaid
flowchart LR
  U[閲覧者] --> CF[Cloudflare]
  CF <-->|Tunnel| T1[cloudflared]
  CF <-->|Tunnel| T2[cloudflared]
  subgraph M[ミニPC / k3s server]
    T1
    B1[blog]
    F[Flux]
  end
  subgraph P[Pi 3 B+ / k3s agent]
    T2
    B2[blog]
  end
  T1 --> S[blog Service]
  T2 --> S
  S --> B1
  S --> B2
```

Piのserverは移行せず、ミニPCに新しいクラスタを作ってマニフェストを適用し直す。blogは状態を持たないので、データ移行は要らない。その後Piのk3sを消し、agentとして参加させる。

この構成でもserverは1台なので、ミニPCが止まると障害時のPodの再配置などはできなくなる。家の回線や電源が止まれば、blogも止まる。

### フェーズ3: スマートホーム

ミニPCにHome Assistantなどを載せる。詳細は後述。

### 将来: ローカルLLM

LLM用の機械は別に用意し、ミニPCの役割は変えない。詳細は後述。

## 技術選定

| 領域 | 採用 | 理由 |
| --- | --- | --- |
| OS | Pi: Raspberry Pi OS Lite 64bit、ミニPC: Debian安定版（デスクトップなし） | どちらもDebian系で手順をそろえられる。変化が少なく、放置に強い |
| Kubernetes | k3s（stableチャネル、版は固定） | 軽く、arm64とx86_64を混在できる。執筆時点のstableは v1.37.4+k3s1 |
| データストア | フェーズ1: SQLite、フェーズ2以降: 組み込みetcd | etcdは書き込みが多く、microSDに向かない。ミニPCでetcdにしておけば、後からserverを増やせる |
| 外部公開 | Cloudflare Tunnel | ポート開放も固定IPも不要。`ktsu2i.dev` は既にCloudflareにある |
| blogの配信 | nginx | 静的ファイルを配るだけなので十分。今の本番とほぼ同じ応答になることも確認済み |
| Ingress | フェーズ2まで使わない | 公開するのはblogだけなので、cloudflaredからServiceへ直接つなぐ。アプリが2つ以上になったらTraefikを検討する |
| マニフェスト | Kustomize | `kubectl` だけで適用できる |
| デプロイ | フェーズ1: 手動の `kubectl apply -k`、フェーズ2: Flux | Piの少ないメモリに常駐物を増やさない |
| シークレット | フェーズ1: 手動作成、フェーズ2: SOPS + age | 平文のシークレットはGitに入れない |
| ストレージ | フェーズ2まで永続ボリュームなし、フェーズ3: local-path | Longhornのような分散ストレージは、ミニPCが3台そろってから検討する |

### 採用しなかったもの

| 候補 | 理由 | 見直すとき |
| --- | --- | --- |
| Arch Linux | 常に更新が必要で、アプリをコンテナで動かすこの用途では最新である利点が小さい | 2台目や仮想マシンで試す |
| Talos Linux | SSHがなくk3sも使わないので、設計が変わる | Kubernetesの運用に慣れた後 |
| Proxmox | 最初の1台には構成が複雑になる | Home Assistant OSを同居させたいとき |
| Traefik | ファイルを配るnginxの代わりにはならない。振り分け先もまだ1つ | アプリが2つ以上になったとき |
| OpenResty | Luaで処理を挟む必要がない | リクエストごとの処理を書きたいとき |

OSは後から入れ替えられる。blogだけの間はデータを持たないので、入れ直してGitの設定を適用し、Secretを登録し直せばよい。

そのために、設定は必ずGitに残し、Secretの元の値はパスワードマネージャーなどに控える。

## k3sの設定

### フェーズ1（Pi）

Raspberry Pi OSでは、`/boot/firmware/cmdline.txt` の既存の行の末尾に次を足して再起動する。改行は入れない。

```text
cgroup_memory=1 cgroup_enable=memory
```

`/etc/rancher/k3s/config.yaml` は、k3sを入れる前に置く。

```yaml
disable:
  - traefik
  - servicelb
  - metrics-server
  - local-storage
secrets-encryption: true
```

残る標準コンポーネントはCoreDNSだけになる。metrics-serverがないので `kubectl top` は使えない。メモリはPi上の `free -m` で見る。

### フェーズ2（ミニPC）

```yaml
cluster-init: true
disable:
  - traefik
  - servicelb
secrets-encryption: true
```

`cluster-init` で組み込みetcdを使う。serverは1台か3台で運用し、2台にはしない（2台では1台の故障にも耐えられない）。**Piはetcdに参加させない。**

Piには次のようなラベルとtaintを付け、許可したPodだけを載せる。

```sh
kubectl label node pi3 homelab/tier=low-memory
kubectl taint node pi3 homelab/low-memory=true:NoSchedule
```

blogとcloudflaredにはこのtaintへのtolerationを付け、2つのノードに分散させる。コンテナイメージはarm64とamd64の両方を用意する。

## ネットワークとセキュリティ

- ノードは有線でつなぎ、ルーターのDHCP予約でIPアドレスを固定する。
- 家のLANは、k3sが内部で使う `10.42.0.0/16` と `10.43.0.0/16` に重ならないようにする。
- ノード間で開けるポートは、TCP 6443（agent→server）、UDP 8472、TCP 10250。serverを3台にするならserver間のTCP 2379-2380も要る。**いずれもインターネットには開けない。**
- cloudflaredは外向きのポート7844（TCP/UDP）を使う。
- NetworkPolicyで、cloudflaredから家のLANへの通信を遮断する。公開側が侵害されても、スマートホーム機器に届きにくくするため。
- SSHは鍵認証だけにする。外出先からの管理が必要になったら、VPN（TailscaleやCloudflare Zero Trustなど）を使う。

## リポジトリ構成（案）

```text
homelab/
├── docs/
├── apps/
│   ├── blog/
│   │   ├── base/
│   │   └── overlays/{pi,prod}/
│   └── cloudflared/
│       ├── base/
│       └── overlays/{pi,prod}/
├── infrastructure/      # フェーズ2以降: 監視など
├── clusters/home/       # フェーズ2以降: Fluxの入口
└── nodes/               # k3sのconfig.yamlとセットアップ手順
```

Dockerfileとイメージのビルドはblogリポジトリに置き、homelabには「何をどう動かすか」だけを置く。

## バックアップ

- フェーズ1: Gitのマニフェストから作り直せる。Tunnelのトークンはダッシュボードで取り直せる。
- フェーズ2: etcdスナップショット、k3sのserver token、ageの秘密鍵を、クラスタの外に保管する。
- フェーズ3: Home Assistantの設定を毎日、別の機器かCloudflare R2へ保存する。**復元も一度試す。**

## スマートホームへの備え

今は作らない。後で困らないように、方針だけ決めておく。

- Home Assistantの公式ページが挙げるPiの構成は、Pi 4か5でRAM 2GB以上。**Pi 3 B+には載せず、ミニPCで動かす。**
- 方式は次の2つ。スマートホームの作業を始めるときに決める。

| 方式 | 長所 | 短所 |
| --- | --- | --- |
| k3s上のコンテナ（第一候補） | blogと同じ方法で管理できる | Home Assistantの「アプリ」（旧アドオン）が使えず、MQTTなども自分で動かす |
| Home Assistant OS（専用機かVM） | 公式の推奨で、アプリも使える。k3sが壊れても家電の操作に影響しない | 管理の仕組みがk3sと分かれる |

- k3sに載せる場合は、機器の自動検出のために `hostNetwork` を使い、データのあるミニPCにPodを固定する。
- Zigbeeを使うなら、USB接続よりLAN接続のコーディネーターがよい。Podを特定のノードに縛らずに済む。
- Home Assistantはblog用のTunnelで公開しない。外からはVPN経由で使う。
- 照明や鍵は、クラスタが止まっても手で操作できる製品を選ぶ。

## ローカルLLMへの備え

- **LLMのためにミニPCのRAMを増やさない。** LLMの速さは主にメモリの帯域で決まり、安いミニPCでは容量を増やしても遅い。
- 常時動かすblogや家電の操作を、LLMの負荷や故障から切り離す。
- ミニPCを何台も並べても、1つのLLMはほとんど速くならない。

| 段階 | 構成 |
| --- | --- |
| 1. 試す | 手元のMac（M4 Pro、24GB）でOllamaかLM Studioを動かす |
| 2. つなぐ | k3sにOpen WebUIなどの画面を置き、LAN内のMacのLLMにつなぐ |
| 3. 専用機 | GPU付きのデスクトップを1台足し、k3sのGPUノードにする |

段階2で接続先のURLを設定として分けておけば、段階3では主にURLの変更だけで移れる。GPUは値動きが激しいので、必要になってから選ぶ。

## ロードマップ

| フェーズ | やること | 完了条件 |
| --- | --- | --- |
| 0 | Piに64bit OSを入れ、有線接続とIP固定を済ませる | SSHで入れる |
| 1 | Piでk3s、blog、cloudflaredを動かす | ステージングURLで表示でき、[合格基準](./blog.md#piで動かし続けられるかの合格基準)を判定した |
| 2 | ミニPCをserver、Piをagentにし、Fluxを入れて本番を切り替える | `ktsu2i.dev` が自宅から配信され、切り戻しも試した |
| 3 | スマートホームを始める | 設定のバックアップから復元できた |
| 4 | 必要ならミニPCを3台にする | serverを1台止めても動き続ける |
| 任意 | ローカルLLMを試す（Macだけなら、いつでも始められる） | k3s上の画面からLLMを使える |

## 参考資料

- [K3s: Requirements](https://docs.k3s.io/installation/requirements)
- [K3s: Resource Profiling](https://docs.k3s.io/reference/resource-profiling)
- [K3s: Packaged Components](https://docs.k3s.io/installation/packaged-components)
- [HP EliteDesk 800 G6 Miniのレビュー（ServeTheHome）](https://www.servethehome.com/hp-elitedesk-800-g6-mini-35w-1l-pc-review/)
- [中古ミニPC 6機種の比較](https://kaumae-kurabe.com/chuko-mini-pc/)
- [Raspberry Pi 3 Model B+](https://www.raspberrypi.com/products/raspberry-pi-3-model-b-plus/)
- [Pi 3でのk3sサーバーの動作報告](https://gist.github.com/janeczku/4b2f4684b092635a325f51eb8d7a6f4f)（個人による古い報告を含む）
- [Cloudflare Tunnel: Kubernetes](https://developers.cloudflare.com/tunnel/deployment-guides/kubernetes/)
- [Cloudflare Tunnel: Firewall](https://developers.cloudflare.com/cloudflare-one/networks/connectors/cloudflare-tunnel/configure-tunnels/tunnel-with-firewall/)
- [Home Assistant: Raspberry Piへのコンテナ版の導入](https://www.home-assistant.io/installation/raspberrypi-other/)
