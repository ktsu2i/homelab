# blogのホスト設計

最終更新: 2026-12-25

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
  H[homelabリポジトリ] -->|Flux| K[k3s]
  R -->|イメージ取得| K
  V[閲覧者] --> C[Cloudflare] <-->|Tunnel| D[cloudflared] --> S[staging / nginx]
  D --> P[本番 / nginx]
```

HTTPSはCloudflareが受け持つ。クラスタ側での証明書の管理は要らない。

配信にはnginxを使う。Traefikは[後から足すもの](./architecture.md#後から足すもの)、OpenRestyは[採用しなかったもの](./architecture.md#採用しなかったもの)に書いた。

## コンテナイメージ

GitHub Actionsで作る。正はblogリポジトリ側で、[PR #153](https://github.com/ktsu2i/blog/pull/153) で追加した。要点は次のとおり。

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
3. `ghcr.io/ktsu2i/blog:<CIの実行番号>-<コミットSHA>` としてGHCRに送る。`latest` は使わない。
4. GHCRのパッケージを公開にする。blogリポジトリは公開なので、中身を隠す必要はない。非公開のままなら `imagePullSecrets` が要る。

## リリースの流れ

**`main` にマージ → stagingで確認 → 本番に出す。** stagingで確認したイメージを、作り直さずにそのまま本番に出す。

```mermaid
flowchart LR
  PR[blogのPR] -->|マージ| I[イメージ作成]
  I -->|Fluxがタグを更新| S[staging.ktsu2i.dev]
  S -->|確認して、自動で作られたPRをマージ| P[ktsu2i.dev]
```

1. blogのPRは、手元の `pnpm dev` とCIで確認してマージする。
2. GitHub Actionsがイメージを作り、GHCRに送る。
3. Fluxが新しいイメージを見つけ、homelabの `apps/blog/staging` のタグを書き換えて `main` にコミットし、反映する。
4. homelabのGitHub Actionsが、`apps/blog/production` のタグをstagingと同じ値にするPRを作る。すでにあれば更新する。
5. `staging.ktsu2i.dev` で確認する。
6. 4のPRをマージすると、Fluxが本番に反映する。

**自分でやるのは、1と5と6だけ。** 本番のマージを人が行うのは、壊れたものを公開しないため。

反映の状況は `flux get kustomizations` と `flux get images all` で見る。本番を前の版に戻すときは、6のPRをRevertしてマージする。stagingを戻すときは、先に自動更新を止める。Fluxの導入と操作は [flux.md](../guide/flux.md) を参照。

`main` に未確認の変更を溜めると、急ぎの修正だけを先に出しにくくなる。マージしたら早めに確認して本番に出す。

### 自動化のしくみ

- イメージのタグは `<CIの実行番号>-<コミットSHA>`。コミットSHAだけでは順番が分からないので、Fluxは実行番号が最大のものを最新とみなす。
- 設定は [blog-image.yaml](../../clusters/homelab/blog-image.yaml)。書き換える場所は、stagingの `newTag` の後ろの `$imagepolicy` というコメントで示す。**このコメントを消すと、自動更新が止まる。**
- 本番のPRは [propose-production.yaml](../../.github/workflows/propose-production.yaml) が作る。
- Fluxのデプロイキーは、homelabに書き込める。クラスタに侵入されると `main` を書き換えられるおそれがあるが、手間が減る利点を取った。

GitHub Actionsから自宅へ直接デプロイはしない。Kubernetes APIを外部に開けることになるため。

PRごとのプレビュー環境は作らない。必要になったら検討する。

## マニフェスト

- **blog:** [apps/blog](../../apps/blog)。stagingと本番の違いは、名前空間、イメージのタグ、stagingのバナーだけ。共通部分は `base` に置く。バナーはイメージに含めず、stagingのnginxに足した設定（`banner.conf`）でHTMLに差し込む。
- **cloudflared:** [apps/cloudflared](../../apps/cloudflared)。トークンはGitに入れず、Secretに手で登録する。

NetworkPolicyで通信を次のように絞っている。2026-12-24に手元のDocker上のk3s v1.37.4+k3s1で、この制限が効くことを確かめた。

| 通信 | 可否 |
| --- | --- |
| cloudflared → stagingと本番のblog | 許可 |
| cloudflared → Cloudflare（7844、443） | 許可 |
| cloudflared → 家のLANなどのプライベートアドレス、Tailscale（100.64.0.0/10） | 遮断 |
| それ以外のPod → blog | 遮断 |
| blog → 外部 | 遮断 |

cloudflaredのメモリ値は仮置きなので、`kubectl top pod` で測って直す。

ノードが1台の間は `replicas: 1` のままにする。2台目を足したら `replicas: 2` にし、別々のノードに分ける。

## ステージングで動かす

手順は [setup.md](../guide/setup.md) に分けた。`staging.ktsu2i.dev` はCloudflare Accessで自分だけに制限する。検索エンジンへの重複登録も防げる。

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
