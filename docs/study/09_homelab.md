# 9. homelab を読み解く

## ゴール

- Kustomize で、staging と本番の差を管理できる。
- このリポジトリのマニフェストを、1行ずつ説明できる。
- 変更を「差分を見る → 反映 → 確認 → 戻す」の流れで行える。

ここからは、リポジトリの直下で作業する。

```sh
cd ~/repos/homelab
kubectl config current-context
```

**`study` と出ることを確かめてから進む。**

## Kustomize

staging と本番のマニフェストは、ほとんど同じ。丸ごとコピーすると、片方だけ直し忘れる。**Kustomize** は、共通部分（base）と違い（overlay）を分けて書く仕組みで、`kubectl` に入っている。

```text
apps/blog/
├── base/          共通の Deployment、Service、NetworkPolicy
├── staging/       名前空間とイメージのタグだけ
└── production/    名前空間とイメージのタグだけ
```

合成した結果を表示する。この段階では、クラスタに何も起こらない。

```sh
kubectl kustomize apps/blog/staging
```

base の `image: ghcr.io/ktsu2i/blog` にタグが付き、すべてに `namespace: blog-staging` が入っている。本番との差も見る。

```sh
diff <(kubectl kustomize apps/blog/staging) <(kubectl kustomize apps/blog/production)
```

名前空間の違いが見える。タグが違うときは、それも出る。

配布されているアプリを入れるときは、**Helm** もよく使う。設定値を埋めてマニフェストを作る、パッケージ管理の道具。今の homelab では使っていない。

## 読む

[blog.yaml](../../apps/blog/base/blog.yaml) を開き、下の表を隠して1行ずつ説明してみる。

| 部分 | 単元 |
| --- | --- |
| Deployment、`replicas`、`selector`、`labels` | [3](03_deployment.md) |
| `automountServiceAccountToken`、`securityContext` | [7](07_security.md) |
| `resources`、`readinessProbe`、`livenessProbe` | [6](06_debug.md) |
| `volumes`、`emptyDir` | [7](07_security.md)、[8](08_storage.md) |
| Service、`targetPort: http` | [4](04_service.md) |
| NetworkPolicy | [7](07_security.md) |

[cloudflared.yaml](../../apps/cloudflared/cloudflared.yaml) も同じように読む。Service がないのは、cloudflared が外へつなぎに行く側で、クラスタの中から呼ばれることがないため。

## 動かす

本物の blog を、練習用クラスタで動かす。

```sh
kubectl apply -k apps/blog/staging
kubectl -n blog-staging rollout status deployment/blog
kubectl -n blog-staging get all,networkpolicy
```

`-k` は、Kustomize で合成してから適用する指定。ブラウザーで見る。

```sh
kubectl -n blog-staging port-forward service/blog 8080:80
```

<http://localhost:8080> に blog が出れば成功。Ctrl+C で止める。

次に、`default` 名前空間の `client` からつないでみる。

```sh
kubectl exec client -- wget -T 3 -qO- http://blog.blog-staging/healthz
```

届かない。NetworkPolicy が、cloudflared の名前空間以外を拒否しているため。cloudflared のふりをすると届く。

```sh
kubectl create namespace cloudflared
kubectl -n cloudflared run probe --image=busybox:1.37 --restart=Never --command -- sleep infinity
kubectl -n cloudflared wait --for=condition=Ready pod/probe --timeout=60s
sleep 5
kubectl -n cloudflared exec probe -- wget -T 3 -S -O /dev/null http://blog.blog-staging/
```

`200 OK` が見える。

cloudflared 自体は、練習用クラスタでは動かさない。本物のトークンで動かすと、本番の Tunnel につながってしまう。

## 変更の流れ

### ずれを見つける

誰かが、手で数を変えたとする。

```sh
kubectl -n blog-staging scale deployment/blog --replicas=3
kubectl diff -k apps/blog/staging
```

`diff` は、実物とファイルの差を見せる。`-` が今の状態、`+` が適用した後。**本番に適用する前は、必ず `diff` を見る。**

```sh
kubectl apply -k apps/blog/staging
kubectl -n blog-staging get deployment blog
```

ファイルの内容に戻った。Git にあるものを正とすれば、手で変えたものはいつでも戻せる。

### リリースと切り戻し

```mermaid
flowchart LR
  A[タグを書き換える] --> B[kubectl diff] --> C[kubectl apply] --> D[rollout status] --> E[画面で確認]
  E -->|だめだった| F[Git で Revert] --> B
```

手順の詳細は[リリースの流れ](../design/blog.md#リリースの流れ)にある。

### GitOps

この「Git と実物を見比べて、差を埋める」作業は、2で学んだ調整ループと同じ形をしている。それを自動にするのが **GitOps** で、**Flux** や **Argo CD** が代表的な道具。

homelab では、Flux を使っている（[設定を変える](../guide/operations.md#設定を変える)）。先に手でやっておくと、Flux が何を代わりにやっているのかが分かり、止まったときも自分で直せる。詳しくは[10](10_flux.md)で学ぶ。

## 練習用クラスタと本番の違い

マニフェストは、どちらにも同じものを使える。違うのは、その下の土台。

| | 練習用（minikube） | 本番（ミニ PC の k3s） |
| --- | --- | --- |
| ノード | Docker コンテナ2つ | Debian のマシン1台 |
| Kubernetes | v1.37.0 | v1.37.4+k3s1 |
| 頭脳の部品 | 1つずつ Pod として動く | k3s 本体の中で動く |
| データストア | etcd | SQLite |
| NetworkPolicy | Calico が効かせる | k3s の標準の部品が効かせる |
| ストレージ | アドオンで `local-path` を足す | 標準で `local-path` |
| Secret の保存時の暗号化 | なし | あり |
| CPU | arm64 | amd64 |
| イメージ | `minikube image load` でも渡せる | GHCR から取得する |
| 接続情報 | `~/.kube/config` | `~/.kube/homelab.yaml` |
| コンテキスト名 | `study` | `default` |
| 外部公開 | なし | Cloudflare Tunnel |
| 壊したら | 作り直す | k3s を入れ直し、[Git にない設定](../design/architecture.md#git-にない設定)を登録し直す |

## 卒業試験

何も見ずにできたら、本番の運用に困らない。

1. 練習用クラスタを消し、作り直して、blog を表示する。
2. staging のタグを存在しない値に変えて適用し、原因をコマンドで示してから戻す。
3. 次の流れを、登場するものの名前を挙げて説明する: 閲覧者が `ktsu2i.dev` を開いてから、nginx が応答するまで。

2で書き換えたファイルは、`git restore apps/blog/staging` で戻す。

<details>
<summary>3の答え</summary>

閲覧者のブラウザーは Cloudflare につながり、HTTPS はそこで終わる。Cloudflare は、ミニ PC の cloudflared Pod が内側から張った Tunnel に通信を流す。cloudflared は `blog.blog-production.svc.cluster.local` を CoreDNS で引き、Service `blog` の80番につなぐ。Service は、ラベル `app: blog` を持ち、readiness に成功している Pod の8080番へ届ける。NetworkPolicy は、送り元が cloudflared の名前空間なので許可する。nginx が応答を返す。

</details>

片付ける。

```sh
kubectl delete namespace cloudflared
kubectl delete -k apps/blog/staging
minikube delete -p study
```

## この先

必要になってから学べばよい。順番は、[将来やること](../design/architecture.md#将来やること)のきっかけに合わせる。

| きっかけ | 学ぶこと |
| --- | --- |
| 本番が動いた | [10. Flux と GitOps](10_flux.md) |
| Secret が増えた | [Flux: SOPS](https://fluxcd.io/flux/guides/mozilla-sops/) |
| 公開するアプリが増えた | [Gateway API](https://kubernetes.io/docs/concepts/services-networking/gateway/)、[K3s: Networking Services](https://docs.k3s.io/networking/networking-services) |
| 使用量の推移を見たい | Prometheus、Grafana |
| 版を上げる | [K3s: Upgrades](https://docs.k3s.io/upgrades) |
| 知識を体系的に確かめたい | [KCNA、CKA などの認定試験](https://kubernetes.io/training/) |

## もっと知りたいとき

- [Declarative Management Using Kustomize](https://kubernetes.io/docs/tasks/manage-kubernetes-objects/kustomization/)
- [自宅に Kubernetes 環境を作ってみた（コドモン）](https://tech.codmon.com/entry/2026/12/18/090000): 近い構成の実例

前: [8. ストレージ](08_storage.md) / 次: [10. Flux と GitOps](10_flux.md)
