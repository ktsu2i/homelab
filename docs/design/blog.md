# blogの設計

最終更新: 2026-12-26

`ktsu2i.dev` のblogを、自宅のk3sから配信する。全体の構成は [architecture.md](./architecture.md)、日々の操作は [operations.md](../guide/operations.md#blogをリリースする) を参照。

## 配信

```mermaid
flowchart LR
  V[閲覧者] --> C[Cloudflare] <-->|Tunnel| D[cloudflared]
  D --> P[本番 / nginx]
  D --> S[staging / nginx]
```

- blogはAstroの静的サイト。nginxで配るだけで、データは持たない。
- HTTPSはCloudflareが受け持つ。クラスタでは証明書を管理しない。
- HTMLはCloudflareにキャッシュさせない。`/_astro/` 以下のファイルだけ長期間キャッシュする。
- Podは本番とstagingで1つずつ動かす。

| 環境 | URL | Tunnelの転送先 |
| --- | --- | --- |
| 本番 | `https://ktsu2i.dev` | `http://blog.blog-production.svc.cluster.local:80` |
| staging | `https://staging.ktsu2i.dev` | `http://blog.blog-staging.svc.cluster.local:80` |

マニフェストは [apps/blog](../../apps/blog)。本番とstagingの違いは、名前空間、イメージのタグ、stagingのバナーだけ。

## コンテナイメージ

- [blogリポジトリ](https://github.com/ktsu2i/blog)のGitHub Actionsが作り、GHCRに公開で置く。Dockerfileとnginxの設定もblogリポジトリにある。
- タグは `<CIの実行番号>-<コミットSHA>`。`latest` は使わない。

## リリースの流れ

stagingで確認したイメージを、作り直さずにそのまま本番に出す。

```mermaid
flowchart LR
  PR[blogのPR] -->|マージ| I[イメージ作成]
  I -->|Fluxがタグを更新| S[staging.ktsu2i.dev]
  S -->|確認して、自動で作られたPRをマージ| P[ktsu2i.dev]
```

## 自動化のしくみ

- **staging:** Fluxが実行番号の最も大きいイメージを探し、`apps/blog/staging` のタグを書き換えて `main` にコミットする。設定は [blog-image.yaml](../../clusters/homelab/blog-image.yaml)。
- **本番:** stagingのタグが変わると、[propose-production.yaml](../../.github/workflows/propose-production.yaml) が本番のタグを揃えるPRを作る。マージは人が行う。
- stagingの `newTag` の後ろにある `$imagepolicy` のコメントは、Fluxが書き換える場所の目印。**消すと自動更新が止まる。**
