# 3. PodとDeployment

## ゴール

- Pod、ReplicaSet、Deploymentの関係を説明できる。
- アプリを動かし、数を変え、更新し、前の版に戻せる。
- ラベルとセレクターの役割が分かる。

## 考え方

### Pod

Kubernetesが動かす最小の単位は、コンテナではなく**Pod**。Podは1つ以上のコンテナを包み、中のコンテナは同じIPアドレスを共有する。**普通は1つのPodに1つのコンテナ**と考えてよい。

Podは使い捨てで、消えた後は同じ名前やIPアドレスで戻るとは限らない。

### Deployment

Podを直接作ると、消えたときに誰も作り直さない。そこで**Deployment**に「このPodを2つ保って」と頼む。

```mermaid
flowchart LR
  D[Deployment<br/>版の入れ替えを管理] --> R1[ReplicaSet<br/>数を保つ]
  R1 --> P1[Pod]
  R1 --> P2[Pod]
```

ReplicaSetは、Deploymentが版ごとに作る。自分で直接触ることはほぼない。

### ラベルとセレクター

Kubernetesでは、もの同士を**ラベル**でゆるく結びつける。Podに `app: hello` という札を付け、探す側は「`app: hello` の付いたPod」という条件（**セレクター**）で見つける。

## 手を動かす

### Podを直接作る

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

### Deploymentで作る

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

`template` から下が、作りたいPodのひな形。`pod.yaml` とほぼ同じ形をしている。`selector` と `template` のラベルは、必ず一致させる。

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

もう片方で、Podを1つ消す。

```sh
kubectl delete pod $(kubectl get pods -l app=hello -o jsonpath='{.items[0].metadata.name}')
kubectl get pods
```

すぐに、別の名前のPodが作られる。「2つ」という望ましい状態とのずれを、調整ループが埋めた。`-w` は Ctrl+C で止める。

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

ReplicaSetが2つになり、古いほうの数は0になる。Deploymentは新しいPodを少しずつ増やし、準備ができた分だけ古いPodを減らす。これが**ローリングアップデート**。

中身も確認する。ブラウザーで <http://localhost:8080> を開いてもよい。

```sh
kubectl port-forward deployment/hello 8080:8080
```

`port-forward` は、Macから一時的に中へつなぐ、確認用の道具。Ctrl+Cで止める。

## 壊してみる

存在しないイメージに更新する。

```sh
sed -i '' 's/hello:2/hello:999/' deployment.yaml
kubectl apply -f deployment.yaml
sleep 20
kubectl get pods
```

新しいPodは `ErrImagePull` か `ImagePullBackOff` になるが、**古いPodは動き続けている**。新しい版の準備ができるまで古い版を減らさないので、更新に失敗してもサイトは止まらない。

理由を読む。`READY` が `0/1` のPodの名前をコピーして、`describe` に渡す。

```text
kubectl describe pod hello-xxxxxxxxxx-xxxxx
```

一番下の `Events` に、イメージを取得できなかったことが書いてある。`-l app=hello` で複数のPodをまとめて見ると `Events` は出ないので、**1つずつ名前で指定する**。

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

## homelabでは

[blog.yaml](../../apps/blog/base/blog.yaml)の先頭がDeployment。

- `replicas: 1` なのは、ノードが1台だから。2つにしても、ミニPCが止まれば両方止まる。1つでも、更新は新しいPodの準備を待ってから入れ替わる。
- リリースはタグを書き換えるだけ。切り戻しは、GitのPRをRevertする。`apply` はFluxが代わりに行う（[10](10_flux.md)）が、起こることはこの単元と同じ。
- `labels: { app: blog }` は、YAMLの短い書き方。改行して書いたものと同じ意味。

## 確認問題

1. DeploymentのPodを、`kubectl delete pod` で消し続けるとどうなる？ 本当に消すには？
2. 更新に失敗しても、古い版が動き続けるのはなぜ？
3. `kubectl rollout undo` だけで済ませると、何が困る？

<details>
<summary>答え</summary>

1. 何度でも作り直される。本当に消すなら、Deploymentを消すか `replicas` を0にする。
2. 新しいPodの準備ができるまで、必要な数の古いPodを残すから。
3. ファイルは壊れた版のまま。次の `apply` で再び壊れる。

</details>

## もっと知りたいとき

- [Pods](https://kubernetes.io/docs/concepts/workloads/pods/)
- [Deployments](https://kubernetes.io/docs/concepts/workloads/controllers/deployment/)
- [Labels and Selectors](https://kubernetes.io/docs/concepts/overview/working-with-objects/labels/)

前: [2. クラスタとkubectl](02_cluster.md) / 次: [4. ServiceとDNS](04_service.md)
