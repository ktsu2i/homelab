# 全体設計

最終更新: 2026-12-26

## 方針

- ミニPC 1台でk3sを動かし、blogとVaultwardenをホストする。
- 設定はこのリポジトリに置き、`main` の内容をFluxがクラスタに反映する。
- ルーターのポートは開けない。公開はCloudflare Tunnel、管理はTailscaleを使う。
- 1台構成なので、ミニPC、回線、電源のどれかが止まればサービスも止まる。これは受け入れる。

## 構成

```mermaid
flowchart LR
  U[閲覧者] --> CF[Cloudflare]
  CF <-->|Tunnel| T
  A[自分の端末] -->|Tailscale| V
  subgraph M[ミニPC / Debian / k3s]
    T[cloudflared] --> P[blog 本番 / ktsu2i.dev]
    T --> S[blog staging / staging.ktsu2i.dev]
    V[Vaultwarden]
    F[Flux]
  end
  G[GitHub / GHCR] -->|設定とイメージを取得| M
  V -->|暗号化したバックアップ| R[Cloudflare R2]
```

| アプリ | 名前空間 | 見られる人 |
| --- | --- | --- |
| [blog 本番](./blog.md) | `blog-production` | 誰でも |
| [blog staging](./blog.md) | `blog-staging` | 自分だけ（Cloudflare Access） |
| cloudflared | `cloudflared` | - |
| [Vaultwarden](../guide/vaultwarden.md) | `vaultwarden` | 自分だけ（Tailscale） |
| Flux | `flux-system` | - |

## ハードウェア

| 項目 | 内容 |
| --- | --- |
| 機種 | HP EliteDesk 800 G6 DM（中古、2026-12-24購入、3年保証） |
| CPU | Core i3-10100T（4コア8スレッド） |
| RAM | DDR4 16GB（2スロット、最大64GB） |
| ストレージ | M.2 SSD 256GB |
| ネットワーク | 有線LAN |

## 使っているもの

| 領域 | 採用 |
| --- | --- |
| OS | Debian 13（デスクトップなし、セキュリティ更新は自動） |
| Kubernetes | k3s v1.37.4+k3s1（版は固定、Traefikとservicelbは無効） |
| データストア | SQLite（k3sの標準） |
| 外部公開 | Cloudflare Tunnel |
| 外からの管理 | Tailscale（ミニPCのOSに直接入れる） |
| blogの配信 | nginx |
| イメージの置き場 | GHCR |
| デプロイ | Flux |
| シークレット | `kubectl` で手動作成し、Gitには入れない |
| バックアップ | resticで暗号化してCloudflare R2へ |

k3sの設定は [nodes/homelab/config.yaml](../../nodes/homelab/config.yaml)。ミニPCの `/etc/rancher/k3s/config.yaml` に置く。

## ネットワークとセキュリティ

- LANとTailscaleから使うのは、SSH（TCP 22）とKubernetes API（TCP 6443）。どちらもインターネットには開けない。
- SSHは鍵認証だけにする。
- ミニPCのIPアドレスは、ルーターのDHCP予約で固定する。
- 家のLANは、k3sが使う `10.42.0.0/16` と `10.43.0.0/16` に重ねない。
- ミニPCのTailscaleのキー期限は無効にする。
- Vaultwardenは `tailscale serve` で公開する。`tailscale funnel` は使わない。

NetworkPolicyで、Podの通信を次のように絞る。

| 通信 | 可否 |
| --- | --- |
| cloudflared → stagingと本番のblog | 許可 |
| cloudflared → インターネット（7844、443） | 許可 |
| cloudflared → 家のLAN、Tailscale | 遮断 |
| cloudflared以外のPod → blog | 遮断 |
| blog → 外部 | 遮断 |
| 他のPod → Vaultwarden | 遮断 |
| Vaultwarden → 外部 | 遮断 |
| Vaultwardenのバックアップ → インターネット（443） | 許可 |

## Gitにない設定

ミニPCを作り直すときは、次を登録し直す。値はVaultwardenの外にも控える。

| 場所 | 内容 |
| --- | --- |
| Secret `cloudflared/tunnel-token` | `token`: Tunnelのトークン |
| Secret `vaultwarden/vaultwarden` | `domain`: VaultwardenのURL |
| Secret `vaultwarden/vaultwarden-backup` | `RESTIC_REPOSITORY`、`RESTIC_PASSWORD`、`AWS_ACCESS_KEY_ID`、`AWS_SECRET_ACCESS_KEY` |
| Cloudflare | Tunnelの公開ホスト名、stagingのAccess、R2のバケット `vaultwarden-backup` |
| Tailscale | MagicDNS、HTTPS Certificates、キー期限の無効化、ミニPCでの `tailscale serve` |
| ミニPCのBIOS | 停電から復帰したときの自動起動 |

## リポジトリ構成

```text
homelab/
├── apps/
│   ├── blog/          # base（共通）、staging、production
│   ├── cloudflared/
│   └── vaultwarden/   # 本体、毎日のバックアップ、手で動かす復元用のJob
├── clusters/homelab/  # Fluxに何を反映させるか
├── docs/
│   ├── design/        # 決まったことと、将来やること
│   ├── guide/         # 運用
│   └── study/         # Kubernetesの教材
└── nodes/homelab/     # k3sのconfig.yaml
```

## 将来やること

- 自宅の外からの死活監視を入れる。
- Vaultwardenのバックアップが失敗したら通知する。
- 本家BitwardenからVaultwardenへ一本化する。
- Home Assistantを動かす。外からはTailscale経由で使う。
- ローカルLLMを常時動かしたくなったら、GPU付きの専用機を足す。

次は、必要になったら入れる。

| きっかけ | やること |
| --- | --- |
| 公開するアプリが増えた | Traefikで振り分ける |
| シークレットが増えた | SOPS + ageで暗号化してGitに置く |
| 2台目のノードが欲しくなった | Raspberry Pi 3 B+かミニPCをagentとして足す |
| 1台の故障で止めたくない | ミニPCを計3台にし、データストアを組み込みetcdにする |
