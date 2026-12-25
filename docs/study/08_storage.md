# 8. ストレージ

## ゴール

- Podが消えてもデータを残せる。
- PVC、PV、StorageClassの関係を説明できる。
- 永続ボリュームとバックアップの違いが分かる。

blogはデータを持たないので、今のhomelabにこの単元は要らない。Vaultwardenのような、**データを失うと困るアプリを置く前に**必ず学ぶ。

## 考え方

| 置き場所 | コンテナの再起動 | Podの削除 |
| --- | --- | --- |
| コンテナの中 | 消える | 消える |
| emptyDir | 残る | 消える |
| 永続ボリューム | 残る | 残る |

永続ボリュームには、3つの登場人物がいる。

```mermaid
flowchart LR
  P[Pod] -->|使う| C[PVC<br/>1GBほしい、という申請書]
  C -->|結びつく| V[PV<br/>実際の保存場所]
  S[StorageClass<br/>用意の仕方] -->|自動で作る| V
```

普段書くのはPVCだけ。PVは、StorageClassに従って自動で作られる。

本番のk3sの標準は `local-path` で、**ノードのディスクの中のフォルダ**をそのまま使う。練習用クラスタにも、2で同じ方式を足してある（`storage-provisioner-rancher` アドオン）。minikube標準の `standard` は、複数ノードのクラスタに対応していないため。

## 手を動かす

```sh
kubectl get storageclass
```

`local-path (default)` と `standard` が見える。PVCで何も指定しなければ、`(default)` の付いたほうが使われる。`local-path` の `RECLAIMPOLICY` と `VOLUMEBINDINGMODE` の値を覚えておく。

```yaml
# pvc.yaml
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: diary
spec:
  accessModes: [ReadWriteOnce]
  resources:
    requests:
      storage: 100Mi
```

`ReadWriteOnce` は「1つの**ノード**から読み書きできる」。1つのPodではない点に注意する。

```sh
kubectl apply -f pvc.yaml
sleep 3
kubectl get pvc
```

`Pending` でよい。`WaitForFirstConsumer` なので、使うPodが現れてから場所を決める。

```yaml
# writer.yaml
apiVersion: v1
kind: Pod
metadata:
  name: writer
spec:
  containers:
    - name: app
      image: busybox:1.37
      command: [sh, -c, "date >> /data/diary.txt; cat /data/diary.txt; sleep infinity"]
      volumeMounts:
        - name: data
          mountPath: /data
  volumes:
    - name: data
      persistentVolumeClaim:
        claimName: diary
```

起動するたびに、日時を1行書き足すPod。

```sh
kubectl apply -f writer.yaml
kubectl wait --for=condition=Ready pod/writer --timeout=90s
kubectl get pvc,pv
kubectl logs writer
```

Podを消して、作り直す。

```sh
kubectl delete pod writer --now
kubectl apply -f writer.yaml
kubectl wait --for=condition=Ready pod/writer --timeout=60s
kubectl logs writer
```

日時が2行になった。Podは別物でも、データは残っている。

## 壊してみる

PVCを消す。

```sh
kubectl delete pod writer --now
kubectl delete pvc diary
sleep 10
kubectl get pv
```

PVも、中のデータも消える。`RECLAIMPOLICY` が `Delete` だから。**Podを消すのは安全でも、PVCを消すとデータを失う。** `kubectl delete -f` や `kubectl delete namespace` でPVCを巻き込む事故に、特に気をつける。

## 永続ボリュームはバックアップではない

`local-path` のデータは、1台のノードの、1つのディスクにしかない。次のどれが起きても失われる。

- SSDの故障
- PVCの誤った削除
- アプリの不具合による、データの上書き

また、データはノードに縛られるので、そのPodは別のノードに移れない。`storage: 100Mi` も `local-path` では厳密な上限にならず、超えて書けてしまう。

守るには、**クラスタの外へ定期的にコピーし、復元できるか試す**。復元を試していないバックアップは、あるかどうか分からないのと同じ。

動いているデータベースのファイルを、そのままコピーするのも危ない。書き込みの途中だと壊れることがある。SQLiteなら `.backup` コマンドなど、専用の方法を使う。

## Deployment以外の動かし方

| 種類 | 使いどころ |
| --- | --- |
| Deployment | データを持たないアプリ。まずこれを考える |
| StatefulSet | Podごとに固定の名前とデータが要るもの。複数台のデータベースなど |
| DaemonSet | 全ノードで1つずつ動かすもの。ログの収集など |
| Job | 1回だけ実行して終わる処理 |
| CronJob | 決まった時刻に繰り返す処理。バックアップなど |

CronJobを試す。毎分、日時を出す。

```yaml
# cronjob.yaml
apiVersion: batch/v1
kind: CronJob
metadata:
  name: clock
spec:
  schedule: "* * * * *"
  timeZone: Asia/Tokyo
  jobTemplate:
    spec:
      template:
        spec:
          restartPolicy: Never
          containers:
            - name: clock
              image: busybox:1.37
              command: [date]
```

次の時刻を待たずに、手で1回動かせる。バックアップの動作確認にも使える方法。

```sh
kubectl apply -f cronjob.yaml
kubectl create job clock-now --from=cronjob/clock
kubectl wait --for=condition=Complete job/clock-now --timeout=60s
kubectl logs job/clock-now
```

片付ける。

```sh
kubectl delete job clock-now
kubectl delete -f cronjob.yaml
```

## homelabでは

- blogとcloudflaredは、データを持たない。だから壊れても、作り直すだけで済む。
- Vaultwardenを入れるときは、[設計](../design/architecture.md#パスワードマネージャーvaultwarden)のとおり、永続ボリュームに加えて、毎日家の外へ暗号化したバックアップを送る。
- SQLiteを使うアプリは、レプリカを1つにする。さらに、更新のときに新旧のPodが同時に書かないよう、Deploymentの `strategy` を `Recreate` にするのが安全。

## 確認問題

1. Podを消したときと、PVCを消したとき、データはどうなる？
2. 永続ボリュームがあれば、バックアップは要らない？
3. PVCが `Pending` のまま。必ず異常？

<details>
<summary>答え</summary>

1. Podを消しても残る。PVCを消すと、`Delete` の設定ならデータも消える。
2. 要る。ディスクの故障、誤った削除、上書きからは守れない。
3. 異常とは限らない。`WaitForFirstConsumer` なら、使うPodができるまで待つのが正常。

</details>

## もっと知りたいとき

- [Persistent Volumes](https://kubernetes.io/docs/concepts/storage/persistent-volumes/)
- [minikube: Using Local Path Provisioner](https://minikube.sigs.k8s.io/docs/tutorials/local_path_provisioner/)
- [K3s: Volumes and Storage](https://docs.k3s.io/add-ons/storage)
- [StatefulSets](https://kubernetes.io/docs/concepts/workloads/controllers/statefulset/)
- [CronJob](https://kubernetes.io/docs/concepts/workloads/controllers/cron-jobs/)

前: [7. セキュリティ](07_security.md) / 次: [9. homelabを読み解く](09_homelab.md)
