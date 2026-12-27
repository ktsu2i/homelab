# AGENTS.md

自宅のミニ PC で動かす k3s の設定。構成は [architecture.md](docs/design/architecture.md)、操作は [operations.md](docs/guide/operations.md) を参照。

## ドキュメント

- リポジトリ直下の README は、英語の `README.md` と日本語の `README.ja.md` を置く。片方を変えたら、もう片方も直す。構成が変わったら、図の `docs/assets/overview.svg` も直す。
- それ以外は日本語で書く。アルファベットの語と日本語の間には半角スペースを入れる（例: `blog の設計`、`ミニ PC で動かす`）。「、」「。」「（」などの記号との間には入れない。
- `docs/design` と `docs/guide` には、決まったこと、将来やること（ざっくり）、運用だけを書く。経緯や、完了したセットアップの手順は書かない。
- `KUBECONFIG` は `~/.zshrc` で設定済みなので、手順に `export` を書かない。
- 構成や運用を変えたら、同じ PR でドキュメントも直す。
- 見出しを変えたら、そこへのリンクのアンカーも直す。

| 置き場所 | 書くこと |
| --- | --- |
| `docs/design` | 決まったことと、将来やること |
| `docs/guide` | 日常の運用と障害対応 |
| `docs/study` | Kubernetes の教材 |
| `docs/assets` | README の図（SVG）。日英で共用するので、ラベルは英語にする |

## 設定の変更

- クラスタへの変更は Git を通す。`main` にマージすると Flux が反映する。
- クラスタの外の設定は `infra/` の Terraform で変える。`main` にマージすると GitHub Actions が `apply` する。手元では `apply` しない。
- 取り込みが済んだ `import` ブロックは消さず、`imports.tf` に残す。取り込んだ記録になるので、[Terraform の公式ドキュメント](https://developer.hashicorp.com/terraform/language/import/single-resource)が残すことを勧めている。
- Kubernetes の Secret は SOPS で暗号化し、`*.sops.yaml` として Git に置く。平文の Secret、age の秘密鍵、トークン、kubeconfig、Terraform の state と tfvars は Git に入れない。手で登録する設定を増やしたら、[Git にない設定](docs/design/architecture.md#git-にない設定)に足す。
- `apps/blog/staging/kustomization.yaml` の `$imagepolicy` のコメントは消さない。
- `clusters/homelab/flux-system/` は自動生成なので、手で直さない。

## コミットと PR

- コミットメッセージと PR のタイトルは英語で、Conventional Commits に従う。PR の本文は日本語で書く。
- GitHub Actions を変えたら `hk check --all` を通す。
- Terraform を変えたら `hk check --all`（`terraform fmt` と TFLint を含む）と、変えたディレクトリ（`infra/cloudflare`、`infra/github`、`infra/grafana`）での `terraform validate` を通す。
