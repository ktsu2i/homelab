# 4. Service と DNS

## ゴール

- Pod に直接つながず、Service を挟む理由を説明できる。
- クラスタの中の名前で、別のアプリにつなげる。
- つながらないとき、どこで切れているかを調べられる。

3の `hello` が動いている状態から始める。

## 考え方

### なぜ要るのか

Pod は作り直されるたびに IP アドレスが変わり、数も増減する。つなぐ側が、それを追いかけるのは無理がある。

**Service** は、変わらない名前と IP アドレスを持つ受付。セレクターに合う Pod を探し、準備のできた Pod へ通信を届ける。

```mermaid
flowchart LR
  C[つなぎたい Pod] -->|http://hello| S[Service hello<br/>名前と IP は不変]
  S --> P1[Pod]
  S --> P2[Pod]
```

Service は Deployment を知らない。見るのは **Pod のラベルだけ**。

### 3つのポート

混乱しやすいので、先に整理する。

| 項目 | 意味 | この単元の値 |
| --- | --- | --- |
| Service の `port` | 受付の番号。つなぐ側が使う | 80 |
| Service の `targetPort` | 届け先の Pod の番号 | `http`（= 8080） |
| Pod の `containerPort` | コンテナが待ち受ける番号。名前を付けられる | 8080 |

### Service の種類

| 種類 | 届く範囲 | homelab で使うか |
| --- | --- | --- |
| ClusterIP（標準） | クラスタの中だけ | 使う |
| NodePort | ノードの IP アドレスと、決まったポート | 使わない（練習で一度試す） |
| LoadBalancer | 外部のロードバランサー経由 | 使わない |

## 手を動かす

### Service を作る

```yaml
# service.yaml
apiVersion: v1
kind: Service
metadata:
  name: hello
spec:
  selector:
    app: hello
  ports:
    - name: http
      port: 80
      targetPort: http
```

```sh
kubectl apply -f service.yaml
kubectl get service hello
kubectl get endpointslices -l kubernetes.io/service-name=hello
kubectl get pods -l app=hello -o wide
```

**EndpointSlice** は、Service が見つけた届け先の一覧。Pod の IP アドレスと一致しているはず。入れ替えの途中では、終わりかけの Pod も一時的に載る。

### 中からつなぐ

ClusterIP は Mac から直接は見えない。クラスタの中に、確認用の Pod を置く。

```sh
kubectl run client --image=busybox:1.37 --command -- sleep infinity
kubectl wait --for=condition=Ready pod/client --timeout=60s
kubectl exec client -- wget -qO- http://hello
```

`http://hello` という名前だけでつながった。作った直後は `bad address` や `Connection refused` になることがあるので、数秒待ってやり直す。

何度か呼ぶと、応答する Pod が変わる。

```sh
for i in 1 2 3 4 5 6 7 8; do kubectl exec client -- wget -qO- http://hello/whoami; done
```

振り分けは順番ではなく、ほぼランダム。同じ Pod が続くこともある。

### 名前の仕組み

Service を作ると、CoreDNS がその名前を引けるようにする。正式な名前は、次の形をしている。

```text
hello.default.svc.cluster.local
 │      │      └── ここは決まり文句
 │      └── 名前空間
 └── Service の名前
```

```sh
kubectl exec client -- wget -qO- http://hello.default.svc.cluster.local/whoami
kubectl exec client -- cat /etc/resolv.conf
```

同じ名前空間なら `hello` だけでよい。別の名前空間からは `hello.default` のように、名前空間まで書く。省略できるのは、`resolv.conf` の `search` の行が後ろを補うため。

### Pod が入れ替わっても届く

```sh
kubectl rollout restart deployment/hello
kubectl rollout status deployment/hello
sleep 5
kubectl get endpointslices -l kubernetes.io/service-name=hello
kubectl exec client -- wget -T 3 -qO- http://hello/whoami
```

Pod の IP アドレスは変わったのに、同じ名前でつながる。

届け先の変更が各ノードに行き渡るまでには、少し時間がかかる。入れ替えの直後は、消えた Pod に送られて `timed out` になることがあるので、数秒待ってからつなぐ。`-T 3` は「3秒で諦める」指定で、付けないと2分ほど待たされることがある。

### Mac からつなぐ

確認だけなら、3で使った `kubectl port-forward` で足りる。本番でも同じように使える。

minikube の入門記事では、NodePort と `minikube service` の組み合わせもよく使われる。違いを見ておく。

```sh
kubectl expose deployment hello --name=hello-nodeport --type=NodePort --port=80 --target-port=http
kubectl get service hello-nodeport
```

`PORT(S)` の `80:3xxxx/TCP` は、「ノードの 3xxxx 番に来たら、Service の80番に届ける」という意味。Mac ではノードがコンテナの中にいて、ノードの IP アドレスに直接は届かない。`minikube service` が、代わりに通り道を作る。

```sh
minikube service hello-nodeport -p study --url
```

表示された `http://127.0.0.1:<番号>` をブラウザーで開く。このコマンドを動かしている間だけつながる。Ctrl+C で止めて、片付ける。

```sh
kubectl delete service hello-nodeport
```

## 壊してみる

### セレクターを間違える

```sh
kubectl patch service hello -p '{"spec":{"selector":{"app":"helo"}}}'
sleep 5
kubectl get endpointslices -l kubernetes.io/service-name=hello
kubectl exec client -- wget -T 3 -qO- http://hello
```

届け先が `<unset>` になり、つながらない。**Pod は正常で、エラーもどこにも出ない。** ありがちな間違いなので、「つながらなければ EndpointSlice を見る」と覚える。

```sh
kubectl apply -f service.yaml
```

### 調べる順番

内側から外側へ、1段ずつ確かめる。

1. Pod は `Running` で、`READY` が `1/1` か → `kubectl get pods`
2. Pod に直接つながるか → `kubectl port-forward deployment/hello 8080:8080`
3. Service は届け先を見つけているか → `kubectl get endpointslices`。準備のできていない Pod も載るので、`kubectl describe endpointslices` で `Ready: true` かも見る
4. 名前でつながるか → `kubectl exec client -- wget -qO- http://hello`

## 外に公開するには

自宅のクラスタを公開する方法は、いくつかある。

| 方法 | 特徴 |
| --- | --- |
| NodePort / LoadBalancer | 自宅で使うなら、普通はルーターのポートを開ける必要がある |
| Ingress | 1つの入口から、ホスト名やパスで振り分ける。以前からある仕組み |
| Gateway API | Ingress の後継として勧められている仕組み |
| Cloudflare Tunnel | 中から外へつなぎに行くので、ポートを開けなくてよい。**homelab はこれ** |

入門記事によく出る `ingress-nginx` は、2026年3月に開発が終わった。新しく採用しない。

## homelab では

```text
閲覧者 → Cloudflare ⇄ cloudflared（Pod）→ Service blog:80 → nginx（Pod）:8080
```

- Tunnel の転送先 `http://blog.blog-staging.svc.cluster.local:80` は、「`blog-staging` 名前空間にある、`blog` という Service の80番」という意味。
- cloudflared は別の名前空間にいるので、名前空間まで書く必要がある。
- 公開するアプリが実質1つなので、Ingress も Gateway API もまだ入れていない。

## 確認問題

1. Pod は正常なのに、Service 経由だとつながらない。最初に何を見る？
2. `http://blog.blog-production.svc.cluster.local:80` を日本語で説明すると？
3. Service の `port: 80` と Pod の `8080` が違っても動くのはなぜ？

<details>
<summary>答え</summary>

1. EndpointSlice。空なら、セレクターと Pod のラベルの不一致を疑う。
2. `blog-production` 名前空間にある、`blog` という Service の80番ポート。
3. Service が80番で受け、`targetPort` に書かれた Pod のポートへ届けるから。

</details>

## もっと知りたいとき

- [Service](https://kubernetes.io/docs/concepts/services-networking/service/)
- [DNS for Services and Pods](https://kubernetes.io/docs/concepts/services-networking/dns-pod-service/)
- [Debug Services](https://kubernetes.io/docs/tasks/debug/debug-application/debug-service/)
- [Ingress NGINX Retirement](https://kubernetes.io/blog/2025/11/11/ingress-nginx-retirement/)
- [minikube: Accessing apps](https://minikube.sigs.k8s.io/docs/handbook/accessing/): NodePort と LoadBalancer を手元で試す
- [kube-proxy の仕組み（iximiuz Labs、英語）](https://labs.iximiuz.com/courses/kubelings-dbd840c8/module-04/kube-proxy-dataplane): Service の裏側まで知りたくなったら

前: [3. Pod と Deployment](03_deployment.md) / 次: [5. ConfigMap と Secret](05_config.md)
