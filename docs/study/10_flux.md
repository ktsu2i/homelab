# 10. Flux と GitOps

## ゴール

- `git push` してから Pod が入れ替わるまでに、何が起こるかを説明できる。
- 手で変えたもの、Git から消したものがどうなるかを予想できる。
- 反映されないとき、どこで止まっているかを見つけられる。

## 考え方

### 誰が `apply` するか

9では、自分が `kubectl diff` と `kubectl apply` を実行した。**Flux** は、それをクラスタの中で繰り返す係。2で学んだ調整ループの「望ましい状態」が、Git の中身になったと考えればよい。

```mermaid
flowchart LR
  G[GitHub] -->|1. 取りに行く| S[source-controller]
  S -->|2. 中身を渡す| K[kustomize-controller]
  K -->|3. 合成して適用| A[API サーバー]
  A --> D[Deployment] --> P[Pod]
```

Flux は**内側から取りに行く**。GitHub からクラスタへつなぐ必要がないので、API を外に開けずに済む。

### 2つのリソース

Flux への指示も、マニフェストで書く。

| リソース | 伝えること | 担当 |
| --- | --- | --- |
| `GitRepository` | どのリポジトリの、どのブランチを見るか | source-controller |
| `Kustomization` | その中のどのフォルダを、どう適用するか | kustomize-controller |

どちらも、Flux を入れると使えるようになる種類（**カスタムリソース**）。

**`Kustomization` は2種類ある。** 名前は同じだが別のもの。

| | Kustomize のもの | Flux のもの |
| --- | --- | --- |
| `apiVersion` | `kustomize.config.k8s.io/...` | `kustomize.toolkit.fluxcd.io/...` |
| 役割 | マニフェストの合成のしかた | どのフォルダを反映するか |
| クラスタに入るか | 入らない | 入る |
| homelab での場所 | `apps/` の `kustomization.yaml` | `clusters/homelab/` |

### 2つの間隔

- `GitRepository` の `interval`（homelab は1分）: Git に新しいコミットがないか見る間隔。見つかれば、すぐに反映が始まる。
- `Kustomization` の `interval`（homelab は10分）: コミットがなくても、実物とのずれを直す間隔。

つまり、**push は1分ほどで反映され、手で変えたものは最大で10分ほど残る**。

## 手を動かす

### 準備

練習用クラスタを使う。消していたら、[2](02_cluster.md)の `minikube start` で作り直す。

```sh
kubectl config current-context
```

**`study` と出ることを確かめてから進む。** 本番の `KUBECONFIG` を設定したターミナルなら、`unset KUBECONFIG` するか、新しいターミナルを開く。

Flux を入れる。CLI がなければ、先に `mise use -g flux2@2.10.2` を実行する。

```sh
flux install --components=source-controller,kustomize-controller
kubectl -n flux-system get pods
```

本番で使った `flux bootstrap` は、これに「Flux 自身の設定も Git に入れて管理する」ことを足したもの。練習では使わない。

### 練習用のリポジトリを作る

homelab とは別に、GitHub に公開リポジトリを作る。公開にするのは、鍵の登録を省くため。

```sh
cd ~/repos
gh repo create flux-practice --public --clone
cd flux-practice
git switch -c main 2>/dev/null
mkdir hello
```

`hello/` に4つのファイルを作る。

```yaml
# hello/namespace.yaml
apiVersion: v1
kind: Namespace
metadata:
  name: flux-hello
```

```yaml
# hello/deployment.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: hello
spec:
  replicas: 2
  selector:
    matchLabels: { app: hello }
  template:
    metadata:
      labels: { app: hello }
    spec:
      containers:
        - name: nginx
          image: nginxinc/nginx-unprivileged:stable-alpine
          ports:
            - { name: http, containerPort: 8080 }
          readinessProbe:
            httpGet: { path: /, port: http }
```

```yaml
# hello/service.yaml
apiVersion: v1
kind: Service
metadata:
  name: hello
spec:
  selector: { app: hello }
  ports:
    - { name: http, port: 80, targetPort: http }
```

```yaml
# hello/kustomization.yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
namespace: flux-hello
resources:
  - namespace.yaml
  - deployment.yaml
  - service.yaml
```

```sh
git add . && git commit -m "add hello" && git push -u origin main
```

### Flux に見せる

`sync.yaml` を作り、`<user>` を自分の GitHub のユーザー名に変える。

```yaml
# sync.yaml
apiVersion: source.toolkit.fluxcd.io/v1
kind: GitRepository
metadata:
  name: practice
  namespace: flux-system
spec:
  interval: 1m
  url: https://github.com/<user>/flux-practice
  ref: { branch: main }
---
apiVersion: kustomize.toolkit.fluxcd.io/v1
kind: Kustomization
metadata:
  name: hello
  namespace: flux-system
spec:
  sourceRef: { kind: GitRepository, name: practice }
  path: ./hello
  interval: 10m
  timeout: 1m
  prune: true
  wait: true
```

手で適用するのは、この1回だけ。

```sh
kubectl apply -f sync.yaml
flux get all
kubectl -n flux-hello get deployment,service,pod
```

`hello/` は一度も `apply` していないのに、Pod が動いている。`READY` がまだ `True` でなければ、少し待ってもう一度見る。

### push だけで変える

`replicas` を3にして push する。

```sh
sed -i '' 's/replicas: 2/replicas: 3/' hello/deployment.yaml
git commit -am "scale to 3" && git push
kubectl -n flux-hello get deployment hello -w
```

何もしなくても、1分ほどで `3/3` になる。Ctrl+C で止める。

待ちたくないときは、すぐに動かせる。

```sh
flux reconcile kustomization hello --with-source
```

`--with-source` は「先に Git を見に行く」という指定。付けないと、前に取得した中身のまま適用する。

### 手で変えてみる

次の3つを手で行う。**それぞれどうなるか、先に予想する。**

```sh
kubectl -n flux-hello scale deployment/hello --replicas=1
kubectl -n flux-hello annotate deployment/hello memo=byhand
kubectl -n flux-hello create configmap byhand --from-literal=a=b
```

Git との差を見てから、反映させる。`diff` は、差があるとエラー扱いで終わるが、問題ない。

```sh
flux diff kustomization hello --path ./hello
flux reconcile kustomization hello
kubectl -n flux-hello get deployment hello -o yaml | grep -E 'memo|replicas:'
kubectl -n flux-hello get configmap byhand
```

| 手で変えたもの | 結果 |
| --- | --- |
| `replicas`（Git に書いてある） | 3に戻る |
| `memo`（Flux が管理するものに `kubectl` で足した） | 消える |
| ConfigMap `byhand`（Git にない、別のもの） | **残る** |

Flux が見るのは、自分が作ったものだけ。Git にないものを何でも消すわけではない。

### 一時的に止める

障害対応などで、手の変更を残したいときは止める。

```sh
flux suspend kustomization hello
kubectl -n flux-hello scale deployment/hello --replicas=1
flux reconcile kustomization hello
flux get kustomizations
```

`resource is suspended` と断られ、`SUSPENDED` が `True` になる。**再開すると、すぐに Git の内容へ戻る。**

```sh
flux resume kustomization hello
kubectl -n flux-hello get deployment hello
```

止めたことを忘れると、push しても反映されない。反映されないときは、まず `SUSPENDED` を見る。

### Git から消す

Service のファイルを消し、`kustomization.yaml` からも外す。

```sh
git rm hello/service.yaml
sed -i '' '/service.yaml/d' hello/kustomization.yaml
git commit -am "remove service" && git push
flux reconcile kustomization hello --with-source
kubectl -n flux-hello get service
```

クラスタからも消えた。`prune: true` の働き。`kubectl apply -k` では、ファイルを消しても実物は残る。

Flux は、作ったものの一覧（inventory）を持っていて、一覧にあるのに Git から消えたものを削除する。

```sh
flux tree kustomization hello
```

## 壊してみる

失敗のしかたは、大きく2つある。**どちらも、サイトは止まらない。**

### 合成できない

ファイル名を打ち間違える。同時に、正しい変更も1つ入れておく。

```sh
sed -i '' 's/deployment.yaml/deploymnt.yaml/' hello/kustomization.yaml
sed -i '' 's/replicas: 3/replicas: 2/' hello/deployment.yaml
git commit -am "typo" && git push
flux reconcile source git practice
sleep 5
flux get kustomizations
kubectl -n flux-hello get deployment hello
```

`READY` が `False` になり、`kustomize build failed` と、見つからないファイルの名前が出る。`replicas` も3のまま。合成に失敗すると、**1つも適用されない**。

`REVISION` は、最後に成功したコミットのまま。push したコミットと見比べれば、反映されたかどうかが分かる。

戻す。

```sh
git revert --no-edit HEAD && git push
flux reconcile kustomization hello --with-source
```

### 適用できたが、動かない

存在しないタグにする。3でやった失敗の、Flux 版。

```sh
sed -i '' 's/:stable-alpine/:no-such-tag/' hello/deployment.yaml
git commit -am "bad tag" && git push
flux reconcile source git practice
sleep 70
flux events --for Kustomization/hello
kubectl -n flux-hello get pods
```

今度は適用まで進み、`HealthCheckFailed` が出る。`wait: true` なので、Pod の準備ができるまで見届け、`timeout`（1分）で失敗とした。

古い Pod は `Running` のまま、新しい Pod だけが `ImagePullBackOff` になる。Flux は「動かない」ことまでは教えるが、**自動で前の版には戻さない**。原因は、[6](06_debug.md)と同じく `kubectl describe pod` で調べる。

直すのも、戻すのも Git で行う。

```sh
git revert --no-edit HEAD && git push
flux reconcile kustomization hello --with-source
flux get kustomizations
```

`kubectl rollout undo` で戻しても、次の調整で Git の壊れた版に戻される。

## 反映されないときの調べ方

上流から順に見る。

| 順 | 見るところ | コマンド | よくある原因 |
| --- | --- | --- | --- |
| 1 | `main` に入ったか | `git log origin/main -1` | PR をマージしていない |
| 2 | Git を取得できたか | `flux get sources git` | 鍵が無効、GitHub につながらない |
| 3 | 止めていないか | `flux get kustomizations` | `SUSPENDED` が `True` |
| 4 | 合成と適用ができたか | `flux get kustomizations` の `MESSAGE` | 書き間違い |
| 5 | Pod が動いたか | `kubectl get pods`、`describe` | タグの間違い、設定の誤り |

どこから来たものか分からないときは、逆にたどれる。

```sh
flux trace deployment hello -n flux-hello
```

## homelab では

Flux に渡す最初の1つから、枝分かれしていく。

```mermaid
flowchart LR
  R[GitRepository<br/>flux-system] --> F[Kustomization<br/>flux-system]
  F -->|clusters/homelab| S[blog-staging]
  F --> P[blog-production]
  F --> C[cloudflared]
  F -->|自分自身も| X[Flux の部品]
  S -->|apps/blog/staging| S2[Deployment など]
  P -->|apps/blog/production| P2[Deployment など]
  C -->|apps/cloudflared| C2[Deployment など]
```

次のコマンドは**見るだけ**なので、本番で実行してよい。練習用と混ざらないよう、新しいターミナルで行う。

```sh
export KUBECONFIG=~/.kube/homelab.yaml
flux get all
flux tree kustomization flux-system
flux trace deployment blog -n blog-production
```

- [clusters/homelab](../../clusters/homelab) に `Kustomization` を足せば、Flux が見つけて反映を始める。アプリを増やすときはここに書く。
- staging と本番を別の `Kustomization` にしているので、staging の合成に失敗しても、本番の反映は止まらない。
- **`clusters/homelab/` のファイルを消すと、そのアプリが丸ごと消える。** `prune: true` が、名前空間まで消すため。
- [cloudflared の名前空間](../../apps/cloudflared/namespace.yaml)だけは `prune: disabled` を付けて守っている。中の `tunnel-token` は手で作ったもので、Git から作り直せない。
- `tunnel-token` は Flux の一覧にないので、Flux が触ることはない。k3s 本体や Debian の設定も、Flux の担当ではない。
- `clusters/homelab/flux-system/` は自動生成。手で直さない。
- GitHub や Flux が止まっても、blog は動き続ける。止まるのは、新しい変更の反映だけ。
- staging のタグは、Flux が新しいイメージを見つけて `main` にコミットする（[自動化のしくみ](../design/blog.md#自動化のしくみ)）。Flux が直接 Pod を変えるのではなく、**必ず Git を通す**。

普段の操作は[日常の運用](../guide/operations.md#設定を変える)にある。

## 片付ける

`Kustomization` を消すと、それが作ったものも一緒に消える。

```sh
kubectl config current-context   # study と出ることを確かめる
kubectl -n flux-system delete kustomization hello
kubectl get namespace flux-hello
minikube delete -p study
```

名前空間は `Terminating` になるか、もう消えている。GitHub の `flux-practice` は、リポジトリの Settings の一番下から消せる。

## 確認問題

1. 本番の `replicas` を手で2にした。いつ、どうなる？
2. staging のタグを打ち間違えてマージした。`staging.ktsu2i.dev` は見える？ どこにエラーが出る？
3. 本番に不具合が出た。`kubectl rollout undo` ではなく、どう戻す？
4. push して5分たっても反映されない。最初にどのコマンドで、何を見る？

<details>
<summary>答え</summary>

1. 次の調整（最大で10分ほど）で1に戻る。その前に `main` へ新しいコミットが入れば、もっと早い。
2. 見える。古い Pod が動き続ける。`flux get kustomizations` の `blog-staging` が失敗になり、Pod は `ImagePullBackOff` になる。
3. タグを変えた PR を Revert してマージする。急ぐなら `flux reconcile kustomization blog-production --with-source` で待ち時間を省く。
4. `flux get kustomizations` で、`SUSPENDED`、`READY`、`REVISION`、`MESSAGE` を見る。`REVISION` が古ければ、`flux get sources git` で Git を取得できているかも見る。

</details>

## もっと知りたいとき

- [Flux: Core Concepts](https://fluxcd.io/flux/concepts/)
- [Flux: GitRepository](https://fluxcd.io/flux/components/source/gitrepositories/)
- [Flux: Kustomization](https://fluxcd.io/flux/components/kustomize/kustomizations/)
- [Flux: Image Update Automation](https://fluxcd.io/flux/guides/image-update/): homelab で staging のタグを自動で更新している仕組み

前: [9. homelab を読み解く](09_homelab.md) / [目次に戻る](README.md)
