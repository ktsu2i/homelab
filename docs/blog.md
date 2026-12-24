# blogのホスト設計

最終更新: 2026-12-24

全体の方針は [architecture.md](./architecture.md) を参照。

## 現状

- Astroの静的サイト。サーバー側の処理はなく、`dist` を配るだけでよい。
- Cloudflare Workersの静的アセットとして `ktsu2i.dev` で配信している。
- GitHubとつないだWorkers Buildsが動いている。
- `cloudflare.config.ts` の `domains` に `ktsu2i.dev` が書かれている。**切り替えの前に外す必要がある（後述）。**

## 配信の流れ

```mermaid
flowchart LR
  G[blogリポジトリ] -->|GitHub Actions| R[GHCR]
  H[homelabリポジトリ] -->|kubectl| K[k3s]
  R -->|イメージ取得| K
  V[閲覧者] --> C[Cloudflare] <-->|Tunnel| D[cloudflared] --> S[staging / nginx]
  D --> P[本番 / nginx]
```

HTTPSはCloudflareが受け持つ。クラスタ側での証明書の管理は要らない。

配信にはnginxを使う。Traefikは[後から足すもの](./architecture.md#後から足すもの)、OpenRestyは[採用しなかったもの](./architecture.md#採用しなかったもの)に書いた。

## コンテナイメージ

GitHub Actionsで作る。正はblogリポジトリ側で、[PR #153](https://github.com/ktsu2i/blog/pull/153) で追加する。要点は次のとおり。

`Dockerfile`:

```dockerfile
FROM nginxinc/nginx-unprivileged:stable-alpine
COPY deploy/nginx.conf /etc/nginx/conf.d/default.conf
COPY dist/ /usr/share/nginx/html/
```

blogリポジトリでは、ベースイメージをdigestで固定している。

`deploy/nginx.conf`:

```nginx
server {
    listen 8080;
    server_name _;
    root /usr/share/nginx/html;
    index index.html;

    absolute_redirect off;
    server_tokens off;

    gzip on;
    gzip_types text/css application/javascript application/json image/svg+xml application/xml text/xml;

    error_page 404 /404.html;

    location / {
        try_files $uri $uri/ =404;
        add_header Cache-Control "public, max-age=0, must-revalidate" always;
    }

    location /en/ {
        error_page 404 /en/404.html;
        try_files $uri $uri/ =404;
        add_header Cache-Control "public, max-age=0, must-revalidate" always;
    }

    location /_astro/ {
        try_files $uri =404;
        add_header Cache-Control "public, max-age=31536000, immutable";
    }

    location = /healthz {
        access_log off;
        return 204;
    }

    location ~ /\. {
        return 404;
    }
}
```

この設定は2026-12-24に手元のDockerで試した。

- `dist` の公開ファイル100件すべてが200を返した。
- 日本語版と英語版の404ページ、末尾スラッシュへの転送、`Cache-Control` を本番と比べた。
- 確認した範囲での主な違いは、転送のステータスが307から301に、XMLの `Content-Type` が `application/xml` から `text/xml` に変わること。閲覧には影響しない見込み。

### CI

1. `pnpm build` を実行する。`pnpm exec astro build` では弁護士ドットコムの記事一覧の取得が飛ばされるので使わない。
2. `linux/arm64` と `linux/amd64` のイメージを作る。DockerfileはCOPYだけなので、エミュレーションは要らない。
3. `ghcr.io/ktsu2i/blog:<コミットSHA>` としてGHCRに送る。`latest` は使わない。
4. GHCRのパッケージを公開にする。blogリポジトリは公開なので、中身を隠す必要はない。非公開のままなら `imagePullSecrets` が要る。

## リリースの流れ

**`main` にマージ → stagingで確認 → 本番に出す。** stagingで確認したイメージを、作り直さずにそのまま本番に出す。

```mermaid
flowchart LR
  PR[blogのPR] -->|マージ| I[イメージ作成]
  I --> S[staging.ktsu2i.dev]
  S -->|確認してhomelabにPR| P[ktsu2i.dev]
```

1. blogのPRは、手元の `pnpm dev` とCIで確認してマージする。
2. GitHub Actionsがイメージを作り、GHCRに送る。
3. homelabの `apps/blog/staging` のタグを新しいコミットSHAに書き換え、`kubectl apply -k apps/blog/staging` で反映する。
4. `staging.ktsu2i.dev` で確認する。
5. homelabに、`apps/blog/production` のタグをstagingと同じ値にするPRを作る。
6. マージし、手元の `main` を更新してから `kubectl apply -k apps/blog/production` で反映する。

前の版に戻すときは、5のPRをRevertして6を行う。

`main` に未確認の変更を溜めると、急ぎの修正だけを先に出しにくくなる。マージしたら早めに確認して本番に出す。

### 後で自動化すること

手動の流れが一通り動いたら、Fluxを入れる。

- **staging:** Fluxが新しいイメージを見つけ、homelabのタグを書き換えて反映する。
- **本番:** タグの変更は今までどおりPRで行い、マージ後の反映だけを自動にする。
- イメージのタグに、順番が分かる番号を足す。コミットSHAだけでは、Fluxがどれが最新か判断できない。

GitHub Actionsから自宅へ直接デプロイはしない。Kubernetes APIを外部に開けることになるため。

PRごとのプレビュー環境は作らない。必要になったら検討する。

## マニフェスト

`<...>` は置き換える。

### blog

stagingと本番は、名前空間とイメージのタグだけが違う。共通部分を `base` に置く。

`apps/blog/base/kustomization.yaml`:

```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - blog.yaml
```

`apps/blog/staging/kustomization.yaml`（本番は `production` に置き、`blog-staging` を `blog-production` にする）:

```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
namespace: blog-staging
resources:
  - namespace.yaml
  - ../base
images:
  - name: ghcr.io/ktsu2i/blog
    newTag: <commit-sha>
```

`apps/blog/staging/namespace.yaml`:

```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: blog-staging
```

`apps/blog/base/blog.yaml`:

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: blog
spec:
  replicas: 1
  selector:
    matchLabels: { app: blog }
  template:
    metadata:
      labels: { app: blog }
    spec:
      automountServiceAccountToken: false
      securityContext:
        runAsNonRoot: true
        runAsUser: 101
        seccompProfile: { type: RuntimeDefault }
      containers:
        - name: nginx
          image: ghcr.io/ktsu2i/blog
          ports:
            - { name: http, containerPort: 8080 }
          securityContext:
            allowPrivilegeEscalation: false
            readOnlyRootFilesystem: true
            capabilities: { drop: [ALL] }
          resources:
            requests: { cpu: 10m, memory: 24Mi }
            limits: { memory: 64Mi }
          readinessProbe:
            httpGet: { path: /healthz, port: http }
          livenessProbe:
            httpGet: { path: /healthz, port: http }
            periodSeconds: 30
          volumeMounts:
            - { name: tmp, mountPath: /tmp }
      volumes:
        - name: tmp
          emptyDir: {}
---
apiVersion: v1
kind: Service
metadata:
  name: blog
spec:
  selector: { app: blog }
  ports:
    - { name: http, port: 80, targetPort: http }
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: blog
spec:
  podSelector: {}
  policyTypes: [Ingress, Egress]
  ingress:
    - from:
        - namespaceSelector:
            matchLabels: { kubernetes.io/metadata.name: cloudflared }
      ports:
        - { protocol: TCP, port: 8080 }
```

### cloudflared

```yaml
apiVersion: v1
kind: Namespace
metadata:
  name: cloudflared
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: cloudflared
  namespace: cloudflared
spec:
  replicas: 1
  selector:
    matchLabels: { app: cloudflared }
  template:
    metadata:
      labels: { app: cloudflared }
    spec:
      automountServiceAccountToken: false
      securityContext:
        runAsNonRoot: true
        runAsUser: 65532
        seccompProfile: { type: RuntimeDefault }
      containers:
        - name: cloudflared
          image: cloudflare/cloudflared:2026.12.2
          args: [tunnel, --no-autoupdate, --metrics, "0.0.0.0:2000", run]
          env:
            - name: TUNNEL_TOKEN
              valueFrom:
                secretKeyRef: { name: tunnel-token, key: token }
          securityContext:
            allowPrivilegeEscalation: false
            readOnlyRootFilesystem: true
            capabilities: { drop: [ALL] }
          resources:
            requests: { cpu: 10m, memory: 48Mi }
            limits: { memory: 128Mi }
          readinessProbe:
            httpGet: { path: /ready, port: 2000 }
          livenessProbe:
            httpGet: { path: /ready, port: 2000 }
            initialDelaySeconds: 30
            periodSeconds: 30
            failureThreshold: 6
---
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: cloudflared
  namespace: cloudflared
spec:
  podSelector: {}
  policyTypes: [Ingress, Egress]
  egress:
    - to:
        - namespaceSelector:
            matchLabels: { kubernetes.io/metadata.name: kube-system }
      ports:
        - { protocol: UDP, port: 53 }
        - { protocol: TCP, port: 53 }
    - to:
        - namespaceSelector:
            matchExpressions:
              - key: kubernetes.io/metadata.name
                operator: In
                values: [blog-staging, blog-production]
      ports:
        - { protocol: TCP, port: 8080 }
    - to:
        - ipBlock:
            cidr: 0.0.0.0/0
            except: [10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16]
      ports:
        - { protocol: TCP, port: 7844 }
        - { protocol: UDP, port: 7844 }
        - { protocol: TCP, port: 443 }
```

cloudflaredのメモリ値は仮置きなので、`kubectl top pod` で測って直す。

トークンはGitに入れず、手で登録する。`tunnel-token.txt` は末尾に改行を入れずに作り、登録したら消す。

```sh
kubectl -n cloudflared create secret generic tunnel-token --from-file=token=./tunnel-token.txt
```

ノードが1台の間は `replicas: 1` のままにする。2台目を足したら `replicas: 2` にし、別々のノードに分ける。

## ステージングで動かす

1. ミニPCに [k3sの設定](./architecture.md#k3sの設定) を置き、版を固定してk3sを入れる。
2. CloudflareでTunnelを作り、トークンをSecretに登録する。
3. cloudflaredとstagingのblogを適用する。本番用はまだ適用しない。
4. Tunnelに `staging.ktsu2i.dev` を追加し、転送先を `http://blog.blog-staging.svc.cluster.local:80` にする。
5. Cloudflare Accessでステージングを自分だけに制限する。検索エンジンへの重複登録も防げる。
6. 日英のページ、RSS、OG画像、404ページを確認する。

この間も、本番はWorkersのまま変えない。

### 本番に切り替える条件

数日動かし、次をすべて満たしたら切り替える。

- 主要なページ、RSS、404ページが正しく表示される。
- k3sとPodが意図せず再起動していない。
- ミニPCを再起動した後、手を加えなくてもblogが復帰する。
- イメージの更新を一度試し、新しい版に入れ替わった。

## 本番の切り替え

`ktsu2i.dev` は今、Workerのカスタムドメインになっている。これを外してからTunnelに向ける。**入れ替えの間、短い停止が起こりうる。**

1. `apps/blog/production` を、stagingで確認したタグで適用する。Podが `Ready` になったことを確かめる。
2. `ktsu2i.dev` のDNSレコードとWorkerのドメイン設定を記録する。
3. Workerを `workers.dev` のURLでも見られるようにする。切り戻し先の確認に使う。
4. blogリポジトリの `cloudflare.config.ts` から `domains` を消し、デプロイする。残しておくと、次の自動デプロイで `ktsu2i.dev` がWorkerに戻るおそれがある。
5. ダッシュボードで、Workerのカスタムドメインが外れたことを確認する。残っていれば外す。
6. すぐにTunnelへ `ktsu2i.dev` を追加し、転送先を `http://blog.blog-production.svc.cluster.local:80` にする。
7. 主要なページと `https://ktsu2i.dev/feed.xml` を確認する。

### 切り戻し

1. Tunnelから `ktsu2i.dev` を外し、DNSにTunnel向けのCNAMEが残っていれば消す。
2. Workerに `ktsu2i.dev` をカスタムドメインとして付け直す。
3. `cloudflare.config.ts` の `domains` も元に戻す。

切り替えから約1か月は、Workerを切り戻し先として残す。その間もWorkers Buildsを動かし続ければ、中身が最新の記事に保たれる。

### Workersの廃止

約1か月安定して動いたら、次を片付ける。

1. Workers Buildsの連携を外し、Workerを削除する。
2. blogリポジトリから `cloudflare.config.ts`、`cf` の依存、`deploy` スクリプト、`public/.assetsignore` を消し、`AGENTS.md` などの説明を直す。

廃止した後は切り戻し先がなくなり、自宅の障害が直るまでblogは止まる。DNS、Tunnel、Accessは引き続きCloudflareを使う。

## 運用上の注意

- **可用性はWorkersより下がる。** 停電、回線障害、機器の故障がそのまま停止につながる。自宅で運用する経験を得るための移行と割り切る。
- CloudflareはHTMLを標準ではキャッシュしない。自宅が止まると、ページは表示できなくなる。
- Cache RulesでHTMLもキャッシュすれば影響を減らせるが、記事を出すたびにキャッシュの削除が要る。最初は入れない。
- 外形監視は自宅の外に置く。クラスタ内の監視では、回線ごと落ちたときに気付けない。

## 参考資料

- [Workers: Custom Domains](https://developers.cloudflare.com/workers/configuration/routing/custom-domains/)
- [Cloudflare Tunnel: Routing](https://developers.cloudflare.com/tunnel/concepts/routing/)
- [Cloudflare Tunnel: Kubernetes](https://developers.cloudflare.com/tunnel/deployment-guides/kubernetes/)
- [Cloudflare Cache: Default Cache Behavior](https://developers.cloudflare.com/cache/concepts/default-cache-behavior/)
