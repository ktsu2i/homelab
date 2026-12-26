# 5. ConfigMap と Secret

## ゴール

- 設定をイメージの外に出す理由を説明できる。
- 環境変数とファイルの、2通りで値を渡せる。
- Secret が「何を守り、何を守らないか」を説明できる。

3と4の `hello`、`client` が動いている状態から始める。

## 考え方

staging と本番で設定が違うたびにイメージを作り直すと、**確認したものと本番で動くものが別物になる**。イメージは同じにして、違うところだけを外から渡す。

| 種類 | 入れるもの |
| --- | --- |
| ConfigMap | 見られても困らない設定 |
| Secret | パスワード、トークン、鍵 |

渡し方は2つある。

| 渡し方 | 元の値を変えたとき |
| --- | --- |
| 環境変数 | 動いている Pod には反映されない。Pod の作り直しが要る |
| ファイル（ボリューム） | しばらくすると、ファイルの中身が変わる。アプリが読み直すかは別の話 |

`subPath` という指定でファイルを1つだけ置いた場合は、ファイルでも自動では変わらない。

## 手を動かす

### ConfigMap を作る

```yaml
# configmap.yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: hello-config
data:
  GREETING: "こんにちは"
  index.html: |
    <h1>Hello from ConfigMap</h1>
```

`|` は、次の行からの改行をそのまま残す YAML の書き方。

### Pod に渡す

```yaml
# config-demo.yaml
apiVersion: v1
kind: Pod
metadata:
  name: config-demo
spec:
  containers:
    - name: nginx
      image: hello:1
      env:
        - name: GREETING
          valueFrom:
            configMapKeyRef:
              name: hello-config
              key: GREETING
      volumeMounts:
        - name: html
          mountPath: /usr/share/nginx/html
  volumes:
    - name: html
      configMap:
        name: hello-config
        items:
          - key: index.html
            path: index.html
```

ファイルを渡すには2か所書く。`volumes` で「何を用意するか」、`volumeMounts` で「どこに置くか」。`name` でつながる。

```sh
kubectl apply -f configmap.yaml -f config-demo.yaml
kubectl wait --for=condition=Ready pod/config-demo --timeout=60s
kubectl exec config-demo -- printenv GREETING
kubectl exec config-demo -- curl -s localhost:8080
```

同じ `hello:1` なのに、表示が変わった。マウントした場所にあった元のファイルは、隠れて見えなくなる。

### 値を変えてみる

```sh
sed -i '' -e 's/こんにちは/こんばんは/' -e 's/from ConfigMap/again/' configmap.yaml
kubectl apply -f configmap.yaml
```

1〜2分待ってから見る。

```sh
sleep 90
kubectl exec config-demo -- printenv GREETING
kubectl exec config-demo -- curl -s localhost:8080
```

環境変数は「こんにちは」のまま、ファイルだけが変わっている。Deployment で環境変数の変更を反映するには、`kubectl rollout restart deployment/<名前>` で Pod を作り直す。

### Secret を作る

本物の秘密は使わず、練習用の値で試す。

```sh
printf 'dummy-token-123' | kubectl create secret generic demo-token --from-file=token=/dev/stdin
kubectl get secret demo-token -o yaml
kubectl get secret demo-token -o jsonpath='{.data.token}' | base64 -d
```

`-o yaml` で見える値は暗号ではない。**base64 という、誰でも元に戻せる書き換え**にすぎない。3行目のように、すぐ読める。

本物の値を入れるときは、`--from-literal=token=本物の値` を使わない。シェルの履歴に残る。標準入力から渡せば残らない。

## Secret は何を守るのか

| 場面 | 守られるか |
| --- | --- |
| マニフェストに書いて Git に入れる | **守られない。** base64 は暗号ではない |
| Secret を読む権限のある人が見る | 守られない。権限を絞るしかない |
| Pod を作れる人が、Pod に読ませて見る | 守られない。同じ名前空間なら読める |
| サーバーのディスクを覗かれる | 標準では守られない。保存時の暗号化を有効にすると守りが増える |

ConfigMap と分ける意味は、アクセス権を別にでき、うっかり表示する事故を減らせることにある。

## 壊してみる

存在しない Secret を参照する。

```yaml
# missing-secret.yaml
apiVersion: v1
kind: Pod
metadata:
  name: missing-secret
spec:
  containers:
    - name: app
      image: busybox:1.37
      command: [sh, -c, 'echo "tokenの長さ: ${#TOKEN}"; sleep infinity']
      env:
        - name: TOKEN
          valueFrom:
            secretKeyRef:
              name: not-yet
              key: token
```

```sh
kubectl apply -f missing-secret.yaml
sleep 10
kubectl get pod missing-secret
kubectl describe pod missing-secret | grep -A 10 Events
```

`CreateContainerConfigError` になり、足りない Secret の名前が出る。後から作ると、自動で動き出す。

```sh
printf 'dummy' | kubectl create secret generic not-yet --from-file=token=/dev/stdin
kubectl wait --for=condition=Ready pod/missing-secret --timeout=60s
kubectl logs missing-secret
```

片付ける。

```sh
kubectl delete pod config-demo missing-secret --now
kubectl delete configmap hello-config
kubectl delete secret demo-token not-yet
```

## homelab では

- [cloudflared.yaml](../../apps/cloudflared/cloudflared.yaml) は、Secret `tunnel-token` を環境変数 `TUNNEL_TOKEN` として受け取る。Secret がないと、いま見た `CreateContainerConfigError` になる。
- Secret の値は SOPS + age で暗号化して Git に置き、Flux がクラスタの中で復号する。base64 と違い、age の秘密鍵がなければ戻せない。
- 本番の k3s の設定には `secrets-encryption: true` を入れ、保存時に暗号化している。練習用の minikube では暗号化していないので、本物の秘密は入れない。

## 確認問題

1. Secret の YAML を、公開リポジトリに入れてよい？
2. 環境変数で渡した ConfigMap を変えたのに、アプリの動きが変わらない。なぜ？
3. staging と本番で、イメージを分けないほうがよい理由は？

<details>
<summary>答え</summary>

1. そのままではだめ。base64 は誰でも戻せる。SOPS などで暗号化してから入れる。誤って入れたら、消すだけでなくトークンを作り直す。
2. 環境変数はコンテナの起動時に決まる。`kubectl rollout restart` で作り直す。
3. staging で確認したものと、本番で動くものが同じだと言えなくなるから。

</details>

## もっと知りたいとき

- [ConfigMaps](https://kubernetes.io/docs/concepts/configuration/configmap/)
- [Secrets](https://kubernetes.io/docs/concepts/configuration/secret/)
- [Good practices for Kubernetes Secrets](https://kubernetes.io/docs/concepts/security/secrets-good-practices/)

前: [4. Service と DNS](04_service.md) / 次: [6. ヘルスチェックとデバッグ](06_debug.md)
