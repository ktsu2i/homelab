# homelab

[English](README.md) | 日本語

自宅のミニ PC で k3s を動かし、[ktsu2i.dev](https://ktsu2i.dev) の blog と、自分用の Vaultwarden と AdGuard Home をホストするための設定。

![全体像: blog は Cloudflare Tunnel で公開し、Vaultwarden と AdGuard Home には Tailscale でつなぎ、Flux が GitHub から反映し、Alloy がメトリクスとログを Grafana Cloud に送る](docs/assets/overview.svg)

自宅のルーターのポートは開けていない。詳しくは[全体設計](docs/design/architecture.md)を参照。

## ハードウェア

ミニ PC 1台ですべて動かしている。

| 項目 | 内容 |
| --- | --- |
| 機種 | HP EliteDesk 800 G6 DM（中古） |
| CPU | Core i3-10100T（4コア8スレッド） |
| RAM | DDR4 16GB |
| ストレージ | M.2 SSD 256GB |
| ネットワーク | 有線 LAN |
| OS | Debian 13 |

## 動いているもの

| アプリ | 役割 | 見られる人 |
| --- | --- | --- |
| [blog](https://github.com/ktsu2i/blog) 本番 | [ktsu2i.dev](https://ktsu2i.dev)。Astro の静的サイトを nginx で配信する | 誰でも |
| [blog](https://github.com/ktsu2i/blog) staging | 本番に出す前の確認 | 自分だけ（Cloudflare Access） |
| [Vaultwarden](https://github.com/dani-garcia/vaultwarden) | パスワード管理。毎日 Cloudflare R2 にバックアップする | 自分だけ（Tailscale） |
| [AdGuard Home](https://github.com/AdguardTeam/AdGuardHome) | DNS で広告とトラッカーを止める | 自分だけ（Tailscale） |
| [cloudflared](https://github.com/cloudflare/cloudflared) | Cloudflare Tunnel で blog を公開する | - |
| [Grafana Alloy](https://github.com/grafana/alloy) | メトリクス、ログ、Kubernetes のイベントを Grafana Cloud に送る | - |
| [Flux](https://github.com/fluxcd/flux2) | このリポジトリの内容をクラスタに反映する | - |

## 使っているもの

| 領域 | 採用 |
| --- | --- |
| Kubernetes | [k3s](https://k3s.io) |
| 外部公開 | Cloudflare Tunnel |
| 自分用のアクセス | Tailscale |
| デプロイ | Flux、GHCR |
| クラスタの外の設定 | Terraform、GitHub Actions |
| シークレット | SOPS + age |
| バックアップ | restic、Cloudflare R2 |
| 死活監視 | Grafana Cloud の Synthetic Monitoring |
| メトリクスとログ | Grafana Alloy、Grafana Cloud |

## ドキュメント

| 用途 | 置き場所 | 内容 |
| --- | --- | --- |
| 設計 | [docs/design](docs/design) | [全体設計と将来やること](docs/design/architecture.md)、[blog](docs/design/blog.md) |
| 運用 | [docs/guide](docs/guide) | [日常の運用と障害対応](docs/guide/operations.md)、[Vaultwarden の運用](docs/guide/vaultwarden.md)、[AdGuard Home の運用](docs/guide/adguard.md) |
| 勉強 | [docs/study](docs/study/README.md) | Kubernetes を1から学ぶ教材（全10単元） |
