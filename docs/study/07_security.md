# 7. セキュリティ

## ゴール

- 「破られた後に被害を広げない」という考え方が分かる。
- `securityContext` の各行の意味を説明できる。
- NetworkPolicy で通信を絞り、効いているか確かめられる。

`hello` と `client` が動いている状態から始める。

## 考え方

アプリに穴が見つかることは避けられない。そこで、**破られてもできることを最小限にしておく**。守る場所は3つある。

| 守る場所 | 防ぎたいこと | 使うもの |
| --- | --- | --- |
| コンテナの権限 | ノードの乗っ取り | securityContext |
| Kubernetes API の権限 | クラスタの操作 | ServiceAccount、RBAC |
| 通信 | 他のアプリや、家の LAN への侵入 | NetworkPolicy |

## コンテナの権限を絞る

コンテナはホストとカーネルを共有するので、仮想マシンより隔離が弱い。余計な権限は外しておく。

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
      automountServiceAccountToken: false
      securityContext:
        runAsNonRoot: true
        runAsUser: 101
        seccompProfile:
          type: RuntimeDefault
      containers:
        - name: nginx
          image: hello:2
          ports:
            - name: http
              containerPort: 8080
          securityContext:
            allowPrivilegeEscalation: false
            readOnlyRootFilesystem: true
            capabilities:
              drop: [ALL]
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
          volumeMounts:
            - name: tmp
              mountPath: /tmp
      volumes:
        - name: tmp
          emptyDir: {}
```

| 項目 | 意味 |
| --- | --- |
| `runAsNonRoot` / `runAsUser` | 管理者（root）で動かさない |
| `seccompProfile` | 危険なシステムコールを塞ぐ、標準の設定を使う |
| `allowPrivilegeEscalation: false` | 起動した後に権限を増やせなくする |
| `readOnlyRootFilesystem` | 中のファイルを書き換えられなくする |
| `capabilities: drop: [ALL]` | root の権限を細かく分けたものを、すべて外す |

nginx は `/tmp` に一時ファイルを書くので、そこだけ `emptyDir`（空の一時フォルダ）を用意する。

```sh
kubectl apply -f deployment.yaml
kubectl rollout status deployment/hello
kubectl exec deployment/hello -- id
kubectl exec deployment/hello -- touch /usr/share/nginx/html/hacked
kubectl exec deployment/hello -- touch /tmp/ok
```

3つ目は `Read-only file system` で失敗し、4つ目は成功する。

Kubernetes には、推奨度を3段階にまとめた **Pod Security Standards** がある。一番厳しい `restricted` に合っているか、実際には変更せずに確かめる。

```sh
kubectl label --dry-run=server --overwrite namespace default pod-security.kubernetes.io/enforce=restricted
```

警告に出るのは、絞っていない `client` のほう。`hello` は出てこない。

## Kubernetes API の権限を絞る

Pod は **ServiceAccount** という身分を持ち、何もしなければ、API に名乗るためのトークンが中に置かれる。

```sh
kubectl exec client -- ls /var/run/secrets/kubernetes.io/serviceaccount
```

何ができるかは **RBAC** で決まる。

| 種類 | 意味 |
| --- | --- |
| Role / ClusterRole | 「Pod を見てよい」などの権限のまとまり。前者は名前空間の中だけ |
| RoleBinding / ClusterRoleBinding | その権限を、誰に渡すか |

`can-i` で、できるかどうかを調べられる。

```sh
kubectl auth can-i delete pods
kubectl auth can-i list secrets --as=system:serviceaccount:default:default
```

自分は `yes`、Pod の標準の身分は `no` になる。API を使わないアプリには、トークンも渡さない。それが `automountServiceAccountToken: false`。

## 通信を絞る

### 3つの規則

標準では、**クラスタ内のどの Pod からどの Pod へも通信できる**。NetworkPolicy は、次の規則で効く。

1. どのポリシーにも選ばれていない Pod は、すべて許可。
2. 選ばれた Pod は、その方向（受信の Ingress、送信の Egress）について、**書かれたもの以外すべて拒否**。
3. 複数のポリシーは足し算。「拒否」を書く方法はない。

ここでの `Ingress` は「受信」の意味で、4で出てきた公開の仕組みの Ingress とは別物。

### 試す

NetworkPolicy を実際に効かせるのは、Pod 同士をつなぐ部品（CNI）。対応していないと、**書いてもエラーにならず、黙って無視される**。minikube の公式ドキュメントは、標準の部品（kindnet）を非対応として Calico を案内しているので、2で `--cni=calico` を付けた。動いているか確かめる。

```sh
kubectl -n kube-system rollout status daemonset/calico-node
```

`not found` なら、`--cni=calico` なしで作っている。後から替えるより、[2の手順](02_cluster.md#クラスタを作る)で作り直すほうが早い。なお、minikube v1.39.0 で試すと、標準の部品でも受信の制限は効いた。公式の説明と実物がずれることもあるので、**効いているかは自分で通信を試して確かめる**。

まず、誰からでも届くことを確認する。

```sh
kubectl exec client -- wget -T 3 -qO- http://hello
```

`access: granted` のラベルを持つ Pod だけに許可する。

```yaml
# networkpolicy.yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: hello
spec:
  podSelector:
    matchLabels:
      app: hello
  policyTypes: [Ingress, Egress]
  ingress:
    - from:
        - podSelector:
            matchLabels:
              access: granted
      ports:
        - protocol: TCP
          port: 8080
```

- `podSelector` は、守りたい相手。
- `port` は、Service の80ではなく **Pod の8080**を書く。
- `Egress` を挙げたのに `egress` の中身がないので、`hello` からの送信はすべて拒否になる。

```sh
kubectl apply -f networkpolicy.yaml
sleep 5
kubectl exec client -- wget -T 3 -qO- http://hello
```

今度は届かない。ラベルを付けると届く。

```sh
kubectl label pod client access=granted
sleep 5
kubectl exec client -- wget -T 3 -qO- http://hello
```

送信も止まっているか、名前解決で確かめる。

```sh
kubectl exec deployment/hello -- timeout 5 nslookup kubernetes.default.svc.cluster.local
```

失敗する。DNS への問い合わせも、送信の一つだから。**送信を絞ったら、必要な Pod には DNS（53番）を許可する。** 忘れると「名前だけ引けない」という分かりにくい故障になる。

## 壊してみる

`-` の有無で意味が変わる、有名な落とし穴がある。

```text
# A: 「dev名前空間」かつ「app: web」
- from:
    - namespaceSelector: { matchLabels: { env: dev } }
      podSelector: { matchLabels: { app: web } }

# B: 「dev名前空間のすべて」または「同じ名前空間のapp: web」
- from:
    - namespaceSelector: { matchLabels: { env: dev } }
    - podSelector: { matchLabels: { app: web } }
```

B は、思ったより広く許可してしまう。YAML としてはどちらも正しいので、エラーは出ない。**ポリシーは、許可したい通信と拒否したい通信の両方を、実際に試して確かめる。**

`kubectl port-forward` で確かめてはいけない。ノードの側から Pod に入るため、ポリシーで拒否していても通る。

片付ける。

```sh
kubectl delete -f networkpolicy.yaml
kubectl label pod client access-
```

## homelab では

[blog.yaml](../../apps/blog/base/blog.yaml) と [cloudflared.yaml](../../apps/cloudflared/cloudflared.yaml) は、この単元の内容でできている。

- blog の `podSelector: {}` は「この名前空間のすべての Pod」。受信は cloudflared の名前空間からだけ、送信はすべて拒否。
- cloudflared の送信は、DNS、blog の8080番、Cloudflare へのポートだけを許可する。
- `except` に家の LAN で使われるアドレスを書き、**cloudflared が破られても、家の中の機器には届かない**ようにしている。
- 本番の k3s は、NetworkPolicy を効かせる部品を標準で持っている。Calico を足す必要はない。

## 確認問題

1. NetworkPolicy が1つもない名前空間の通信は、どうなっている？
2. 送信を絞ったら、名前でつながらなくなった。何を忘れた？
3. `readOnlyRootFilesystem` を付けたら起動しなくなった。どう直す？

<details>
<summary>答え</summary>

1. すべて許可されている。
2. DNS（UDP と TCP の53番）への送信の許可。
3. ログで書き込もうとした場所を調べ、そこだけに `emptyDir` をマウントする。

</details>

## もっと知りたいとき

- [Pod Security Standards](https://kubernetes.io/docs/concepts/security/pod-security-standards/)
- [Network Policies](https://kubernetes.io/docs/concepts/services-networking/network-policies/)
- [minikube: Network Policy](https://minikube.sigs.k8s.io/docs/handbook/network_policy/)
- [RBAC Good Practices](https://kubernetes.io/docs/concepts/security/rbac-good-practices/)
- [Kubernetes Network Policy Recipes（英語）](https://github.com/ahmetb/kubernetes-network-policy-recipes)

前: [6. ヘルスチェックとデバッグ](06_debug.md) / 次: [8. ストレージ](08_storage.md)
