# 3. Pod と Deployment

## ゴール

- Pod、ReplicaSet、Deployment の関係を説明できる。
- アプリを動かし、数を変え、更新し、前の版に戻せる。
- ラベルとセレクターの役割が分かる。

## 考え方

### Pod

Kubernetes が動かす最小の単位は、コンテナではなく **Pod**。Pod は1つ以上のコンテナを包み、中のコンテナは同じ IP アドレスを共有する。**普通は1つの Pod に1つのコンテナ**と考えてよい。

Pod は使い捨てで、消えた後は同じ名前や IP アドレスで戻るとは限らない。

### Deployment

Pod を直接作ると、消えたときに誰も作り直さない。そこで **Deployment** に「この Pod を2つ保って」と頼む。

```mermaid
flowchart LR
  D[Deployment<br/>版の入れ替えを管理] --> R1[ReplicaSet<br/>数を保つ]
  R1 --> P1[Pod]
  R1 --> P2[Pod]
```

ReplicaSet は、Deployment が版ごとに作る。自分で直接触ることはほぼない。

### ラベルとセレクター

Kubernetes では、もの同士を**ラベル**でゆるく結びつける。Pod に `app: hello` という札を付け、探す側は「`app: hello` の付いた Pod」という条件（**セレクター**）で見つける。

## 手を動かす

### Pod を直接作る

```yaml
# pod.yaml
apiVersion: v1
kind: Pod
metadata:
  name: lonely
spec:
  containers:
    - name: nginx
      image: hello:1
```

```sh
kubectl apply -f pod.yaml
kubectl wait --for=condition=Ready pod/lonely --timeout=60s
kubectl get pods -o wide
kubectl logs lonely
kubectl delete pod lonely
kubectl get pods
```

消したら、それきり戻らない。

### Deployment で作る

```yaml
# deployment.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: hello
spec:
  replicas: 2
  selector:
    matchLabels:
      app: hello
  template:
    metadata:
      labels:
        app: hello
    spec:
      containers:
        - name: nginx
          image: hello:1
          ports:
            - name: http
              containerPort: 8080
```

`template` から下が、作りたい Pod のひな形。`pod.yaml` とほぼ同じ形をしている。`selector` と `template` のラベルは、必ず一致させる。

```sh
kubectl apply -f deployment.yaml
kubectl rollout status deployment/hello
kubectl get deployment,replicaset,pod -o wide
```

名前が `hello` → `hello-<ハッシュ>` → `hello-<ハッシュ>-<ランダム>` とつながり、親子関係が見える。

### 自動で直るのを見る

ターミナルを2つ開き、片方で変化を見張る。

```sh
kubectl get pods -w
```

もう片方で、Pod を1つ消す。

```sh
kubectl delete pod $(kubectl get pods -l app=hello -o jsonpath='{.items[0].metadata.name}')
kubectl get pods
```

すぐに、別の名前の Pod が作られる。「2つ」という望ましい状態とのずれを、調整ループが埋めた。`-w` は Ctrl+C で止める。

### 数を変える

`deployment.yaml` の `replicas` を `4` にして適用する。

```sh
sed -i '' 's/replicas: 2/replicas: 4/' deployment.yaml
kubectl apply -f deployment.yaml
kubectl rollout status deployment/hello
kubectl get pods -o wide
```

`NODE` を見ると、2台に分かれているはず。確かめたら `2` に戻す。

```sh
sed -i '' 's/replicas: 4/replicas: 2/' deployment.yaml
kubectl apply -f deployment.yaml
```

`kubectl scale` でも数は変えられるが、ファイルと実物がずれる。**変更はファイルに書いて `apply` する**のを基本にする。

### 新しい版に更新する

イメージを `hello:2` に変える。

```sh
sed -i '' 's/hello:1/hello:2/' deployment.yaml
kubectl apply -f deployment.yaml
kubectl rollout status deployment/hello
kubectl get replicaset
```

ReplicaSet が2つになり、古いほうの数は0になる。Deployment は新しい Pod を少しずつ増やし、準備ができた分だけ古い Pod を減らす。これが**ローリングアップデート**。

中身も確認する。ブラウザーで <http://localhost:8080> を開いてもよい。

```sh
kubectl port-forward deployment/hello 8080:8080
```

`port-forward` は、Mac から一時的に中へつなぐ、確認用の道具。Ctrl+C で止める。

## 壊してみる

存在しないイメージに更新する。

```sh
sed -i '' 's/hello:2/hello:999/' deployment.yaml
kubectl apply -f deployment.yaml
sleep 20
kubectl get pods
```

新しい Pod は `ErrImagePull` か `ImagePullBackOff` になるが、**古い Pod は動き続けている**。新しい版の準備ができるまで古い版を減らさないので、更新に失敗してもサイトは止まらない。

理由を読む。`READY` が `0/1` の Pod の名前をコピーして、`describe` に渡す。

```text
kubectl describe pod hello-xxxxxxxxxx-xxxxx
```

一番下の `Events` に、イメージを取得できなかったことが書いてある。`-l app=hello` で複数の Pod をまとめて見ると `Events` は出ないので、**1つずつ名前で指定する**。

戻す方法は2つある。まず、急ぐとき。

```sh
kubectl rollout undo deployment/hello
kubectl rollout status deployment/hello
```

これで動きは戻ったが、ファイルは `hello:999` のまま。次に `apply` すると、また壊れる。ファイルも直して、一致させる。

```sh
sed -i '' 's/hello:999/hello:2/' deployment.yaml
kubectl apply -f deployment.yaml
```

普段は、**ファイルを戻して `apply` する**ほうがよい。

## homelab では

[blog.yaml](../../apps/blog/base/blog.yaml) の先頭が Deployment。

- `replicas: 1` なのは、ノードが1台だから。2つにしても、ミニ PC が止まれば両方止まる。1つでも、更新は新しい Pod の準備を待ってから入れ替わる。
- リリースはタグを書き換えるだけ。切り戻しは、Git の PR を Revert する。`apply` は Flux が代わりに行う（[10](10_flux.md)）が、起こることはこの単元と同じ。
- `labels: { app: blog }` は、YAML の短い書き方。改行して書いたものと同じ意味。

## 確認問題

1. Deployment の Pod を、`kubectl delete pod` で消し続けるとどうなる？ 本当に消すには？
2. 更新に失敗しても、古い版が動き続けるのはなぜ？
3. `kubectl rollout undo` だけで済ませると、何が困る？

<details>
<summary>答え</summary>

1. 何度でも作り直される。本当に消すなら、Deployment を消すか `replicas` を0にする。
2. 新しい Pod の準備ができるまで、必要な数の古い Pod を残すから。
3. ファイルは壊れた版のまま。次の `apply` で再び壊れる。

</details>

## もっと知りたいとき

- [Pods](https://kubernetes.io/docs/concepts/workloads/pods/)
- [Deployments](https://kubernetes.io/docs/concepts/workloads/controllers/deployment/)
- [Labels and Selectors](https://kubernetes.io/docs/concepts/overview/working-with-objects/labels/)

前: [2. クラスタと kubectl](02_cluster.md) / 次: [4. Service と DNS](04_service.md)
