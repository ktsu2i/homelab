# Fluxの導入手順

homelabの `main` にある設定を、Fluxが自動でクラスタに反映するようにする。設計は [blog.md](../design/blog.md#リリースの流れ) を参照。

コマンドはすべてMacで、リポジトリの直下で実行する。

## 仕組み

- `clusters/homelab/` の `blog-staging.yaml`、`blog-production.yaml`、`cloudflared.yaml`、`vaultwarden.yaml` が、`apps/` のどこを反映するかをFluxに伝える。
- `blog-image.yaml` が、新しいblogのイメージを探してstagingのタグを書き換えるようにFluxに伝える。
- Fluxは約1分ごとにGitHubを見に行く。外からクラスタにつなぐ通信はないので、ポートは開けない。
- Gitから消したものは、クラスタからも消える（`prune: true`）。ただし `cloudflared` と `vaultwarden` の名前空間、Vaultwardenの永続ボリュームは、手で登録したSecretやデータを守るため消さない。
- 手で `kubectl apply` や `kubectl edit` をしても、Gitの内容に戻される。

ここでの `Kustomization` はFluxのリソースで、`kustomization.yaml` とは別のもの。

## 1. 準備

```sh
mise use -g flux2@2.10.2
export KUBECONFIG=~/.kube/homelab.yaml
kubectl get nodes      # homelab と出ることを確かめる
flux check --pre
```

## 2. Fluxを入れる

```sh
GITHUB_TOKEN=$(gh auth token) flux bootstrap github \
  --token-auth=false \
  --owner=ktsu2i --repository=homelab --personal \
  --branch=main --path=clusters/homelab \
  --components-extra=image-reflector-controller,image-automation-controller \
  --read-write-key
git pull
```

このコマンドは次のことをする。

- `clusters/homelab/flux-system/` を作り、`main` に直接コミットする。
- クラスタに `flux-system` という名前空間を作り、Fluxを動かす。
- リポジトリに、書き込みできるデプロイキーを登録する。stagingのタグをコミットするため。GitHubのトークンはクラスタに保存しない。

デプロイキーは、登録に使った `gh` のトークンに結びつく。トークンを取り消すとFluxがGitを読めなくなる。そのときは `kubectl -n flux-system delete secret flux-system` の後に、同じコマンドをもう一度実行する。

## 3. 確かめる

```sh
flux check
flux get kustomizations
kubectl get pod -A
```

5つのKustomizationがすべて `READY True` なら成功。`vaultwarden` は、[Secretを登録する](./vaultwarden.md#3-secretを登録する)まで失敗したままになる。`https://ktsu2i.dev` と `https://staging.ktsu2i.dev` も開く。

## 4. 本番のPRを自動で作れるようにする

GitHub ActionsがPRを作ることを許可する。homelabのSettings → Actions → Generalの「Allow GitHub Actions to create and approve pull requests」と同じ設定。

```sh
gh api -X PUT repos/ktsu2i/homelab/actions/permissions/workflow \
  -f default_workflow_permissions=read -F can_approve_pull_request_reviews=true
```

## 普段使うコマンド

| やりたいこと | コマンド |
| --- | --- |
| 状態を見る | `flux get kustomizations` |
| 待たずに反映する | `flux reconcile kustomization blog-staging --with-source` |
| イメージの自動更新の状態を見る | `flux get images all` |
| 新しいイメージをすぐに探す | `flux reconcile image repository blog` |
| stagingの自動更新を止める | `flux suspend image update blog-staging` |
| 失敗の原因を見る | `flux events` と `flux logs --level=error` |
| 自動の反映を一時的に止める | `flux suspend kustomization blog-production` |
| 再開する | `flux resume kustomization blog-production` |

## Fluxをやめるとき

```sh
flux uninstall
```

blogとcloudflaredは動いたまま残る。その後は `kubectl apply -k` での手動の反映に戻る。

## 参考資料

- [Flux: Bootstrap for GitHub](https://fluxcd.io/flux/installation/bootstrap/github/)
- [Flux: Kustomization](https://fluxcd.io/flux/components/kustomize/kustomizations/)
