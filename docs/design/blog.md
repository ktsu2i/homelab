# blog の設計

最終更新: 2026-12-26

`ktsu2i.dev` の blog を、自宅の k3s から配信する。全体の構成は [architecture.md](./architecture.md)、日々の操作は [operations.md](../guide/operations.md#blog-をリリースする) を参照。

## 配信

```mermaid
flowchart LR
  V[閲覧者] --> C[Cloudflare] <-->|Tunnel| D[cloudflared]
  D --> P[本番 / nginx]
  D --> S[staging / nginx]
```

- blog は Astro の静的サイト。nginx で配るだけで、データは持たない。
- HTTPS は Cloudflare が受け持つ。クラスタでは証明書を管理しない。
- HTML は Cloudflare にキャッシュさせない。`/_astro/` 以下のファイルだけ長期間キャッシュする。
- Pod は本番と staging で1つずつ動かす。

| 環境 | URL | Tunnel の転送先 |
| --- | --- | --- |
| 本番 | `https://ktsu2i.dev` | `http://blog.blog-production.svc.cluster.local:80` |
| staging | `https://staging.ktsu2i.dev` | `http://blog.blog-staging.svc.cluster.local:80` |

マニフェストは [apps/blog](../../apps/blog)。本番と staging の違いは、名前空間、イメージのタグ、staging のバナーだけ。

## コンテナイメージ

- [blog リポジトリ](https://github.com/ktsu2i/blog)の GitHub Actions が作り、GHCR に公開で置く。Dockerfile と nginx の設定も blog リポジトリにある。
- タグは `<CIの実行番号>-<コミットSHA>`。`latest` は使わない。

## リリースの流れ

staging で確認したイメージを、作り直さずにそのまま本番に出す。

```mermaid
flowchart LR
  PR[blog の PR] -->|マージ| I[イメージ作成]
  I -->|Flux がタグを更新| S[staging.ktsu2i.dev]
  S -->|確認して、自動で作られた PR をマージ| P[ktsu2i.dev]
```

## 自動化のしくみ

- **staging:** Flux が実行番号の最も大きいイメージを探し、`apps/blog/staging` のタグを書き換えて `main` にコミットする。設定は [blog-image.yaml](../../clusters/homelab/blog-image.yaml)。
- **本番:** staging のタグが変わると、[propose-production.yaml](../../.github/workflows/propose-production.yaml) が本番のタグを揃える PR を作る。マージは人が行う。
- staging の `newTag` の後ろにある `$imagepolicy` のコメントは、Flux が書き換える場所の目印。**消すと自動更新が止まる。**
