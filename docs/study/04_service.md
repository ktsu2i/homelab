# 4. ServiceとDNS

## ゴール

- Podに直接つながず、Serviceを挟む理由を説明できる。
- クラスタの中の名前で、別のアプリにつなげる。
- つながらないとき、どこで切れているかを調べられる。

3の `hello` が動いている状態から始める。

## 考え方

### なぜ要るのか

Podは作り直されるたびにIPアドレスが変わり、数も増減する。つなぐ側が、それを追いかけるのは無理がある。

**Service**は、変わらない名前とIPアドレスを持つ受付。セレクターに合うPodを探し、準備のできたPodへ通信を届ける。

```mermaid
flowchart LR
  C[つなぎたいPod] -->|http://hello| S[Service hello<br/>名前とIPは不変]
  S --> P1[Pod]
  S --> P2[Pod]
```

ServiceはDeploymentを知らない。見るのは**Podのラベルだけ**。

### 3つのポート

混乱しやすいので、先に整理する。

| 項目 | 意味 | この単元の値 |
| --- | --- | --- |
| Serviceの `port` | 受付の番号。つなぐ側が使う | 80 |
| Serviceの `targetPort` | 届け先のPodの番号 | `http`（= 8080） |
| Podの `containerPort` | コンテナが待ち受ける番号。名前を付けられる | 8080 |

### Serviceの種類

| 種類 | 届く範囲 | homelabで使うか |
| --- | --- | --- |
| ClusterIP（標準） | クラスタの中だけ | 使う |
| NodePort | ノードのIPアドレスと、決まったポート | 使わない（練習で一度試す） |
| LoadBalancer | 外部のロードバランサー経由 | 使わない |

## 手を動かす

### Serviceを作る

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

**EndpointSlice**は、Serviceが見つけた届け先の一覧。PodのIPアドレスと一致しているはず。入れ替えの途中では、終わりかけのPodも一時的に載る。

### 中からつなぐ

ClusterIPはMacから直接は見えない。クラスタの中に、確認用のPodを置く。

```sh
kubectl run client --image=busybox:1.37 --command -- sleep infinity
kubectl wait --for=condition=Ready pod/client --timeout=60s
kubectl exec client -- wget -qO- http://hello
```

`http://hello` という名前だけでつながった。作った直後は `bad address` や `Connection refused` になることがあるので、数秒待ってやり直す。

何度か呼ぶと、応答するPodが変わる。

```sh
for i in 1 2 3 4 5 6 7 8; do kubectl exec client -- wget -qO- http://hello/whoami; done
```

振り分けは順番ではなく、ほぼランダム。同じPodが続くこともある。

### 名前の仕組み

Serviceを作ると、CoreDNSがその名前を引けるようにする。正式な名前は、次の形をしている。

```text
hello.default.svc.cluster.local
 │      │      └── ここは決まり文句
 │      └── 名前空間
 └── Serviceの名前
```

```sh
kubectl exec client -- wget -qO- http://hello.default.svc.cluster.local/whoami
kubectl exec client -- cat /etc/resolv.conf
```

同じ名前空間なら `hello` だけでよい。別の名前空間からは `hello.default` のように、名前空間まで書く。省略できるのは、`resolv.conf` の `search` の行が後ろを補うため。

### Podが入れ替わっても届く

```sh
kubectl rollout restart deployment/hello
kubectl rollout status deployment/hello
sleep 5
kubectl get endpointslices -l kubernetes.io/service-name=hello
kubectl exec client -- wget -T 3 -qO- http://hello/whoami
```

PodのIPアドレスは変わったのに、同じ名前でつながる。

届け先の変更が各ノードに行き渡るまでには、少し時間がかかる。入れ替えの直後は、消えたPodに送られて `timed out` になることがあるので、数秒待ってからつなぐ。`-T 3` は「3秒で諦める」指定で、付けないと2分ほど待たされることがある。

### Macからつなぐ

確認だけなら、3で使った `kubectl port-forward` で足りる。本番でも同じように使える。

minikubeの入門記事では、NodePortと `minikube service` の組み合わせもよく使われる。違いを見ておく。

```sh
kubectl expose deployment hello --name=hello-nodeport --type=NodePort --port=80 --target-port=http
kubectl get service hello-nodeport
```

`PORT(S)` の `80:3xxxx/TCP` は、「ノードの3xxxx番に来たら、Serviceの80番に届ける」という意味。Macではノードがコンテナの中にいて、ノードのIPアドレスに直接は届かない。`minikube service` が、代わりに通り道を作る。

```sh
minikube service hello-nodeport -p study --url
```

表示された `http://127.0.0.1:<番号>` をブラウザーで開く。このコマンドを動かしている間だけつながる。Ctrl+Cで止めて、片付ける。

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

届け先が `<unset>` になり、つながらない。**Podは正常で、エラーもどこにも出ない。** ありがちな間違いなので、「つながらなければEndpointSliceを見る」と覚える。

```sh
kubectl apply -f service.yaml
```

### 調べる順番

内側から外側へ、1段ずつ確かめる。

1. Podは `Running` で、`READY` が `1/1` か → `kubectl get pods`
2. Podに直接つながるか → `kubectl port-forward deployment/hello 8080:8080`
3. Serviceは届け先を見つけているか → `kubectl get endpointslices`。準備のできていないPodも載るので、`kubectl describe endpointslices` で `Ready: true` かも見る
4. 名前でつながるか → `kubectl exec client -- wget -qO- http://hello`

## 外に公開するには

自宅のクラスタを公開する方法は、いくつかある。

| 方法 | 特徴 |
| --- | --- |
| NodePort / LoadBalancer | 自宅で使うなら、普通はルーターのポートを開ける必要がある |
| Ingress | 1つの入口から、ホスト名やパスで振り分ける。以前からある仕組み |
| Gateway API | Ingressの後継として勧められている仕組み |
| Cloudflare Tunnel | 中から外へつなぎに行くので、ポートを開けなくてよい。**homelabはこれ** |

入門記事によく出る `ingress-nginx` は、2026年3月に開発が終わった。新しく採用しない。

## homelabでは

```text
閲覧者 → Cloudflare ⇄ cloudflared（Pod）→ Service blog:80 → nginx（Pod）:8080
```

- Tunnelの転送先 `http://blog.blog-staging.svc.cluster.local:80` は、「`blog-staging` 名前空間にある、`blog` というServiceの80番」という意味。
- cloudflaredは別の名前空間にいるので、名前空間まで書く必要がある。
- 公開するアプリが実質1つなので、IngressもGateway APIもまだ入れていない。

## 確認問題

1. Podは正常なのに、Service経由だとつながらない。最初に何を見る？
2. `http://blog.blog-production.svc.cluster.local:80` を日本語で説明すると？
3. Serviceの `port: 80` とPodの `8080` が違っても動くのはなぜ？

<details>
<summary>答え</summary>

1. EndpointSlice。空なら、セレクターとPodのラベルの不一致を疑う。
2. `blog-production` 名前空間にある、`blog` というServiceの80番ポート。
3. Serviceが80番で受け、`targetPort` に書かれたPodのポートへ届けるから。

</details>

## もっと知りたいとき

- [Service](https://kubernetes.io/docs/concepts/services-networking/service/)
- [DNS for Services and Pods](https://kubernetes.io/docs/concepts/services-networking/dns-pod-service/)
- [Debug Services](https://kubernetes.io/docs/tasks/debug/debug-application/debug-service/)
- [Ingress NGINX Retirement](https://kubernetes.io/blog/2025/11/11/ingress-nginx-retirement/)
- [minikube: Accessing apps](https://minikube.sigs.k8s.io/docs/handbook/accessing/): NodePortとLoadBalancerを手元で試す
- [kube-proxyの仕組み（iximiuz Labs、英語）](https://labs.iximiuz.com/courses/kubelings-dbd840c8/module-04/kube-proxy-dataplane): Serviceの裏側まで知りたくなったら

前: [3. PodとDeployment](03_deployment.md) / 次: [5. ConfigMapとSecret](05_config.md)
