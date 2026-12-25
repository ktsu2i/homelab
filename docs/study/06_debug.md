# 6. ヘルスチェックとデバッグ

## ゴール

- readiness と liveness の違いを説明できる。
- requests と limits の役割が分かる。
- 動かない Pod の原因を、決まった手順で絞り込める。

`hello` と `client` が動いている状態から始める。

## 考え方

### ヘルスチェック

プロセスが動いていても、応答できるとは限らない。Kubernetes に確かめ方を教えるのが **probe**。

| 種類 | 問い | 失敗が続くと |
| --- | --- | --- |
| readinessProbe | 今、通信を受けられる？ | Service の届け先から外す。再起動はしない |
| livenessProbe | 起動し直すべき状態？ | コンテナを再起動する |
| startupProbe | 起動は終わった？ | 再起動する。成功するまで、他の2つは待つ |

liveness は慎重に使う。データベースなど**外部の不調を条件に入れると、自分は悪くないのに再起動を繰り返す**。

### CPU とメモリ

| 項目 | 意味 |
| --- | --- |
| requests | 置き場所を決めるための予約。空きが足りるノードに置かれる |
| limits | 使ってよい上限 |

上限を超えたときの動きが、CPU とメモリで違う。

- **CPU**: 遅くなるだけで、止められはしない。
- **メモリ**: 強制終了される（**OOMKilled**）。

`10m` は0.01コア、`64Mi` は約 67MB。

メモリには両方を付け、CPU は requests だけにする、という考え方が広く使われている。CPU の上限は、余っていても使わせない仕組みだから。異論もあり、大勢で使うクラスタでは CPU にも上限を付けることがある。

## 手を動かす

`deployment.yaml` を、次の内容に書き換える。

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
          image: hello:2
          ports:
            - name: http
              containerPort: 8080
          resources:
            requests:
              cpu: 10m
              memory: 24Mi
            limits:
              memory: 64Mi
          readinessProbe:
            httpGet:
              path: /healthz
              port: http
          livenessProbe:
            httpGet:
              path: /healthz
              port: http
            periodSeconds: 30
```

```sh
kubectl apply -f deployment.yaml
kubectl rollout status deployment/hello
kubectl top nodes
kubectl top pods
```

`kubectl top` で実際の使用量が分かる。集めているのは、2で足した metrics-server。`Metrics API not available` と出たり、作った直後の Pod が出なかったりしたら、1分ほど待つ。**limits は勘で決めず、測って決める。**

## 調べ方の型

動かないときは、この順に見る。

```mermaid
flowchart TD
  A[kubectl get pods] --> B{STATUS は？}
  B -->|Pending| C[describe の Events を見る<br/>置ける場所がない]
  B -->|ImagePullBackOff| D[describe の Events を見る<br/>名前、タグ、権限]
  B -->|CreateContainerConfigError| E[describe の Events を見る<br/>ConfigMap か Secret がない]
  B -->|CrashLoopBackOff| F[logs を見る<br/>アプリが落ちている]
  B -->|Running だが0/1| G[describe の Events を見る<br/>readiness の失敗]
  B -->|Running で1/1| H[Service と NetworkPolicy を見る]
```

| 道具 | 分かること |
| --- | --- |
| `kubectl get pods` | どの段階で止まっているか |
| `kubectl describe pod <名前>` | Kubernetes 側で起きたこと。**最後の Events から読む** |
| `kubectl logs <名前>` | アプリ側で起きたこと |
| `kubectl logs <名前> --previous` | 1つ前のコンテナのログ。再起動した後に、落ちる前の様子を見る |
| `kubectl get events --sort-by=.lastTimestamp` | 名前空間全体の出来事 |

**コンテナが起動する前の問題は describe、起動した後の問題は logs**、と覚えると迷いにくい。

## 壊してみる

わざと壊れた Pod を4つ作る。

```yaml
# broken.yaml
apiVersion: v1
kind: Pod
metadata:
  name: broken-a
spec:
  containers:
    - name: app
      image: busybox:1.37
      command: [sh, -c, "echo 'ERROR: config not found'; exit 1"]
---
apiVersion: v1
kind: Pod
metadata:
  name: broken-b
spec:
  containers:
    - name: app
      image: busybox:1.37
      command: [sleep, infinity]
      resources:
        requests:
          memory: 500Gi
---
apiVersion: v1
kind: Pod
metadata:
  name: broken-c
spec:
  containers:
    - name: app
      image: busybox:1.37
      command: [tail, /dev/zero]
      resources:
        limits:
          memory: 32Mi
---
apiVersion: v1
kind: Pod
metadata:
  name: broken-d
spec:
  containers:
    - name: nginx
      image: hello:1
      readinessProbe:
        httpGet:
          path: /no-such-page
          port: 8080
```

```sh
kubectl apply -f broken.yaml
sleep 40
kubectl get pods
```

**答えを見る前に、上の型を使って、4つの原因を自分で調べる。**

<details>
<summary>答え</summary>

**broken-a: アプリが異常終了している。**

```sh
kubectl logs broken-a
```

`CrashLoopBackOff` は原因の名前ではない。「落ちるたびに、間隔を空けて起動し直している」という状態を表す。間隔は最大5分まで延びる。`get` を打つ時点によっては `Error` と表示される。原因はログにある。

何度か動いてから落ちるアプリでは、見たときには次のコンテナが動いていることがある。そのときは `--previous` を付ける。古いログは消えて取れないこともある。

**broken-b: 置けるノードがない。**

```sh
kubectl describe pod broken-b | grep -A 5 Events
```

`Insufficient memory` と出る。500Gi を予約できるノードがない。

**broken-c: メモリの上限を超えた。**

```sh
kubectl describe pod broken-c | grep -A 8 -E 'State:'
```

`OOMKilled` と出る。`kubectl get pods` では `OOMKilled` と `CrashLoopBackOff` が入れ替わって見える。ログには何も残らないので、describe で気付く。

**broken-d: readiness が失敗している。**

```sh
kubectl describe pod broken-d | grep -A 10 Events
```

`Running` だが `0/1`。404が返り、準備ができていないと判断されている。アプリは動いているので、再起動はされない。

</details>

片付ける。

```sh
kubectl delete -f broken.yaml --now
```

### readiness が守ってくれるもの

readiness を間違えたまま更新するとどうなるか。

```sh
sed 's#path: /healthz#path: /nope#' deployment.yaml | kubectl apply -f -
sleep 20
kubectl get pods -l app=hello
kubectl exec client -- wget -qO- http://hello
```

新しい Pod は `0/1` のままで、更新は止まる。古い Pod が応答を続けるので、サイトは無事。元に戻す。

```sh
kubectl apply -f deployment.yaml
kubectl rollout status deployment/hello
```

### ノードの容量不足

本番の k3s で、`Pending` の理由に `disk-pressure` や `untolerated taint` と出たら、ノードのディスクが足りない。kubelet が空きの減少に気付き、新しい Pod を置かせないようにしている。

minikube はこの仕組みを切ってあるので、`disk-pressure` は出ない。代わりに、Docker 用の仮想ディスクが満杯になると、`no space left on device` でイメージの取得や書き込みが失敗する。[1の準備](01_container.md#準備)を見て空きを作る。

## homelab では

- blog の `/healthz` は、nginx が204を返すだけの場所。readiness と liveness の両方で使う。
- blog には、CPU の上限を付けていない。
- cloudflared の liveness は `failureThreshold: 6` と気長に待つ。`/ready` は Cloudflare との接続を見るので、短い回線の不調で再起動させないため。
- cloudflared のメモリの値は仮置き。動かし始めたら `kubectl top pod` で測って直す。

## 確認問題

1. `CrashLoopBackOff` のとき、最初に見るものは？
2. readiness と liveness、失敗すると再起動されるのは？
3. 終了の理由が `OOMKilled` だった。どうする？

<details>
<summary>答え</summary>

1. `kubectl logs <名前>`。もう再起動していたら `--previous` を付ける。ログが空なら、describe で終了の理由を見る。
2. liveness。readiness は、通信の届け先から外すだけ。
3. 普段の使用量を測る。上限が低すぎるなら上げ、増え続けるならメモリリークを疑う。

</details>

## もっと知りたいとき

- [Probes](https://kubernetes.io/docs/concepts/workloads/pods/probes/)
- [Resource Management for Pods and Containers](https://kubernetes.io/docs/concepts/configuration/manage-resources-containers/)
- [Debug Pods](https://kubernetes.io/docs/tasks/debug/debug-application/debug-pods/)
- [トラブルシューティングの図解（learnkube、英語）](https://learnkube.com/troubleshooting-deployments)
- [CPU の limits を使わない理由（Robusta、英語）](https://home.robusta.dev/blog/stop-using-cpu-limits): 一つの立場として読む

前: [5. ConfigMap と Secret](05_config.md) / 次: [7. セキュリティ](07_security.md)
