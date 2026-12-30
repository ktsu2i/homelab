# 全体設計

最終更新: 2026-12-30

## 方針

- ミニ PC 1台で k3s を動かし、blog、Vaultwarden、AdGuard Home をホストする。
- 設定はこのリポジトリに置き、`main` の内容を Flux がクラスタに反映する。
- クラスタの外の設定は、`infra/` の Terraform で管理する。
- ルーターのポートは開けない。公開は Cloudflare Tunnel、管理は Tailscale を使う。
- 1台構成なので、ミニ PC、回線、電源のどれかが止まればサービスも止まる。これは受け入れる。

## 構成

```mermaid
flowchart LR
  U[閲覧者] --> CF[Cloudflare]
  CF <-->|Tunnel| T
  A[自分の端末] -->|Tailscale| V
  A -->|Tailscale| D
  subgraph M[ミニ PC / Debian / k3s]
    T[cloudflared] --> P[blog 本番 / ktsu2i.dev]
    T --> S[blog staging / staging.ktsu2i.dev]
    V[Vaultwarden]
    D[AdGuard Home]
    F[Flux]
    L[Alloy]
  end
  G[GitHub / GHCR] -->|設定とイメージを取得| M
  V -->|暗号化したバックアップ| R[Cloudflare R2]
  L -->|メトリクス、ログ、イベント| O[Grafana Cloud]
```

| アプリ | 名前空間 | 見られる人 |
| --- | --- | --- |
| [blog 本番](./blog.md) | `blog-production` | 誰でも |
| [blog staging](./blog.md) | `blog-staging` | 自分だけ（Cloudflare Access） |
| cloudflared | `cloudflared` | - |
| [Vaultwarden](../guide/vaultwarden.md) | `vaultwarden` | 自分だけ（Tailscale） |
| [AdGuard Home](../guide/adguard.md) | `adguard` | 自分だけ（Tailscale） |
| [Alloy](#メトリクスとログ) | `alloy` | - |
| Flux | `flux-system` | - |

## ハードウェア

| 項目 | 内容 |
| --- | --- |
| 機種 | HP EliteDesk 800 G6 DM（中古、2026-12-24購入、3年保証） |
| CPU | Core i3-10100T（4コア8スレッド） |
| RAM | DDR4 16GB（2スロット、最大 64GB） |
| ストレージ | M.2 SSD 256GB |
| ネットワーク | 有線 LAN |

## 使っているもの

| 領域 | 採用 |
| --- | --- |
| OS | Debian 13（デスクトップなし、セキュリティ更新は自動） |
| Kubernetes | k3s v1.37.4+k3s1（版は固定、Traefik と servicelb は無効） |
| データストア | SQLite（k3s の標準） |
| 外部公開 | Cloudflare Tunnel |
| 外からの管理 | Tailscale（ミニ PC の OS に直接入れる） |
| 広告のブロック | AdGuard Home（Tailscale の端末の DNS） |
| blog の配信 | nginx |
| イメージの置き場 | GHCR |
| デプロイ | Flux |
| クラスタの外の設定 | Terraform（Cloudflare の Tunnel、DNS、staging の Access、Web Analytics、R2 バケット `vaultwarden-backup` と、Grafana Cloud の死活監視とアラート、GitHub のこのリポジトリの ruleset と Environment）。GitHub Actions で反映し、state は R2 のバケット `homelab-tfstate` に置く |
| Terraform の検査 | hk の pre-commit と GitHub Actions で、`terraform fmt` と TFLint を実行する |
| Terraform の `plan` の確認 | GitHub Actions で tfcmt を使い、PR にコメントする |
| Terraform の権限 | PR の `plan` には読み取り用のトークンを渡す。書き込み用は GitHub の Environment `terraform-apply` に置き、`main` の `apply` だけが使う。Synthetic Monitoring のトークンは権限を絞れないので共用する。GitHub の `plan` には、ワークフローの `GITHUB_TOKEN` を渡す |
| シークレット | SOPS + age で暗号化して Git に置き、Flux が復号する |
| シークレットの混入防止 | hk の pre-commit と GitHub Actions で、Secret の暗号化漏れと、betterleaks で見つかるトークンなどを検出する |
| バックアップ | restic で暗号化して Cloudflare R2 へ |
| 死活監視 | Grafana Cloud の Synthetic Monitoring |
| メトリクスとログ | Grafana Alloy で集め、Grafana Cloud に送る。異常は Grafana のアラートで通知する |
| アクセス解析 | Cloudflare Web Analytics（計測タグは Cloudflare が HTML に差し込む。staging も対象） |

k3s の設定は [infra/nodes/homelab/config.yaml](../../infra/nodes/homelab/config.yaml)。ミニ PC の `/etc/rancher/k3s/config.yaml` に置く。

## ネットワークとセキュリティ

- LAN と Tailscale から使うのは、SSH（TCP 22）と Kubernetes API（TCP 6443）。どちらもインターネットには開けない。
- DNS（TCP と UDP の53）は、Tailscale からだけ使う。ミニ PC 自身は使わない。
- SSH は鍵認証だけにする。
- ミニ PC の IP アドレスは、ルーターの DHCP 予約で固定する。
- 家の LAN は、k3s が使う `10.42.0.0/16` と `10.43.0.0/16` に重ねない。
- ミニ PC の Tailscale のキー期限は無効にする。
- Vaultwarden と AdGuard Home の管理画面は `tailscale serve` で公開する。`tailscale funnel` は使わない。

NetworkPolicy で、Pod の通信を次のように絞る。

| 通信 | 可否 |
| --- | --- |
| cloudflared → staging と本番の blog | 許可 |
| cloudflared → インターネット（7844、443） | 許可 |
| cloudflared → 家の LAN、Tailscale | 遮断 |
| cloudflared 以外の Pod → blog | 遮断 |
| blog → 外部 | 遮断 |
| 他の Pod → Vaultwarden | 遮断 |
| Vaultwarden → 外部 | 遮断 |
| Vaultwarden のバックアップ → インターネット（443） | 許可 |
| Tailscale → AdGuard Home（53） | 許可 |
| 家の LAN、他の Pod → AdGuard Home | 遮断 |
| AdGuard Home → インターネット（443、53） | 許可 |
| AdGuard Home → 家の LAN、Tailscale | 遮断 |
| Alloy → ミニ PC の Kubernetes API と kubelet（6443、10250） | 許可 |
| Alloy → インターネット（443） | 許可 |
| Alloy → 他の Pod | 遮断（DNS を除く） |
| 他の Pod → Alloy | 遮断 |

## 死活監視

Grafana Cloud から `https://ktsu2i.dev` を確認する。自宅の外から見るので、ミニ PC や自宅の回線が止まっても気づける。

| 項目 | 内容 |
| --- | --- |
| 確認する場所 | 東京と北カリフォルニア |
| 間隔 | 1分 |
| 成功の条件 | 10秒以内に200が返る |
| 通知の条件 | 5分間の10回のうち、3回以上失敗 |
| 通知先 | メール |

- 無料枠は月10万回で、今の設定で約9万回使う。監視を足すときは間隔を延ばす。
- staging は監視しない。Cloudflare Access のログイン画面が先に返るので、ミニ PC が止まっていても正常に見える。
- 通知先と通知ポリシーは Grafana の画面で設定する。通知ポリシーは Terraform で管理すると全体が上書きされ、メールアドレスも公開リポジトリに出るため。

## メトリクスとログ

Alloy がミニ PC の中で集め、Grafana Cloud に送る。死活監視で「落ちた」とわかったあと、原因を調べるために使う。

| 種類 | 送るもの |
| --- | --- |
| メトリクス | ミニ PC と、すべての名前空間のコンテナの CPU、メモリ、通信量、起動時刻、メモリ不足による停止の回数。ミニ PC のディスクの使用量。間隔は1分 |
| ログ | blog（本番と staging）と cloudflared |
| Kubernetes のイベント | すべての名前空間 |

- Vaultwarden と AdGuard Home のログは送らない。IP アドレスや閲覧先が載るため。Alloy には、この2つのログを読む権限も与えない。
- blog のアクセスログは、訪問者の IP アドレスを `-` に置き換えてから送る。blog の nginx のログの形式を変えるときは、`config.alloy` の置き換えも直す。
- 死活監視のアクセスのログは送らない。
- 無料枠は、メトリクスが1万系列、ログが月 50GB、保存は14日。今の設定のメトリクスは約130系列。送るメトリクスは `config.alloy` で選ぶ。
- ミニ PC のファイルシステムはマウントしない。メトリクスは kubelet から、ログとイベントは Kubernetes API から読む。

### アラート

集めたメトリクスから、次のときにメールで通知する。ルールは [alerting.tf](../../infra/grafana/alerting.tf) に置く。

| アラート | 条件 |
| --- | --- |
| `AlloyDataMissing` | ミニ PC のメトリクスが5分以上届かない |
| `ContainerDown` | Vaultwarden か AdGuard Home のコンテナが、直近10分の半分以上止まっていた。再起動の繰り返しも含む |
| `DiskAlmostFull` | ミニ PC のディスクの使用率が、80% を超えたまま15分たった |

- `AlloyDataMissing` が出ている間は、ほかの2つは判定できないので通知しない。
- `ContainerDown` は、コンテナが動いているかだけを見る。動いたまま応答しない状態は検知しない。

## シークレット

Kubernetes の Secret は `data` と `stringData` の値だけを暗号化し、`*.sops.yaml` として置く。公開鍵は [.sops.yaml](../../.sops.yaml) に書く。

| Secret | キー |
| --- | --- |
| [`alloy/grafana-cloud`](../../apps/alloy/grafana-cloud.sops.yaml) | `METRICS_URL`、`METRICS_USERNAME`、`LOGS_URL`、`LOGS_USERNAME`、`TOKEN`: Grafana Cloud の送信先とトークン |
| [`cloudflared/tunnel-token`](../../apps/cloudflared/tunnel-token.sops.yaml) | `token`: Tunnel のトークン |
| [`vaultwarden/vaultwarden`](../../apps/vaultwarden/vaultwarden.sops.yaml) | `domain`: Vaultwarden の URL |
| [`vaultwarden/vaultwarden-backup`](../../apps/vaultwarden/vaultwarden-backup.sops.yaml) | `RESTIC_REPOSITORY`、`RESTIC_PASSWORD`、`AWS_ACCESS_KEY_ID`、`AWS_SECRET_ACCESS_KEY` |

- リポジトリは公開なので、暗号化した値は誰でも取得できる。**age の秘密鍵が漏れたら、鍵だけでなく、上の値もすべて作り直す。**
- age の秘密鍵は Vaultwarden の外にも控える。なくすと、Git に置いた値を復号できない。

## Git にない設定

ミニ PC を作り直すときは、次を登録し直す。値は Vaultwarden の外にも控える。

| 場所 | 内容 |
| --- | --- |
| Secret `flux-system/sops-age` | `age.agekey`: age の秘密鍵。Mac の `~/Library/Application Support/sops/age/keys.txt` と同じもの |
| Cloudflare | R2 のバケット `homelab-tfstate`、R2 の API トークンと Terraform 用の API トークン（それぞれ読み取り用と書き込み用） |
| GitHub Actions の Variables | `CLOUDFLARE_ACCOUNT_ID`、`GRAFANA_URL`（スタックの URL） |
| Grafana Cloud | Synthetic Monitoring のアクセストークン、Alloy 用の Access Policy とトークン（権限は `metrics:write` と `logs:write`）、通知先のメールアドレス、通知ポリシー、Terraform 用のサービスアカウント2つ（`plan` 用は Viewer、`apply` 用は Editor）とそのトークン |
| GitHub Actions の Secrets | `ACCESS_ALLOWED_EMAIL`、`CLOUDFLARE_API_TOKEN`、`GRAFANA_AUTH`、`GRAFANA_SM_ACCESS_TOKEN`、`TFSTATE_ACCESS_KEY_ID`、`TFSTATE_SECRET_ACCESS_KEY`。`CLOUDFLARE_API_TOKEN`、`GRAFANA_AUTH`、`TFSTATE_*` は読み取り用 |
| GitHub の Environment `terraform-apply` の Secrets | 書き込み用の `CLOUDFLARE_API_TOKEN`、`GRAFANA_AUTH`、`TERRAFORM_GITHUB_TOKEN`（このリポジトリだけに使える fine-grained PAT。権限は Administration の書き込みと Actions の読み取り）、`TFSTATE_ACCESS_KEY_ID`、`TFSTATE_SECRET_ACCESS_KEY` |
| Tailscale | MagicDNS、HTTPS Certificates、キー期限の無効化、Global nameservers、ミニ PC での `tailscale serve` と `tailscale set`（[AdGuard Home の設定](../guide/adguard.md#設定し直す)） |
| AdGuard Home | 管理画面のパスワード、上流の DNS、ブロックリスト |
| ミニ PC の BIOS | 停電から復帰したときの自動起動 |

## リポジトリ構成

```text
homelab/
├── apps/
│   ├── adguard/
│   ├── alloy/
│   ├── blog/          # base（共通）、staging、production
│   ├── cloudflared/
│   └── vaultwarden/   # 本体、毎日のバックアップ、手で動かす復元用の Job
├── clusters/homelab/  # Flux に何を反映させるか
├── infra/             # クラスタの土台と、クラスタの外のもの
│   ├── cloudflare/    # Terraform
│   ├── github/        # Terraform（ruleset と Environment）
│   ├── grafana/       # Terraform（死活監視とアラート）
│   └── nodes/homelab/ # k3s の config.yaml
├── scripts/           # コミット前のチェック
└── docs/
    ├── assets/        # README の図
    ├── design/        # 決まったことと、将来やること
    ├── guide/         # 運用
    └── study/         # Kubernetes の教材
```

## 将来やること

- Vaultwarden のバックアップが失敗したら通知する。
- 本家 Bitwarden から Vaultwarden へ一本化する。
- AdGuard Home を家の LAN 全体で使う。
- Home Assistant を動かす。外からは Tailscale 経由で使う。
- ローカル LLM を常時動かしたくなったら、GPU 付きの専用機を足す。

次は、必要になったら入れる。

| きっかけ | やること |
| --- | --- |
| 公開するアプリが増えた | Traefik で振り分ける |
| 2台目のノードが欲しくなった | Raspberry Pi 3 B+ かミニ PC を agent として足す |
| 1台の故障で止めたくない | ミニ PC を計3台にし、データストアを組み込み etcd にする |
