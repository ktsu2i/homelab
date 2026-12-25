# Kubernetes を1から学ぶ

最終更新: 2026-12-25

Kubernetes を知らない状態から始めて、**このリポジトリのマニフェストを自分で読み、直し、壊れたら調べられる**ようになるための教材。

## 進め方

- 上から順に進める。前の単元で作ったものを、次の単元でも使う。
- 練習はすべて、Mac の中に **minikube** で作るクラスタで行う。ミニ PC も本番の blog も要らない。何度壊してもよい。
- マニフェストはコピーせず、最初の数回は手で打つ。打ち間違いのエラーを読むのも練習になる。
- コマンドを打つ前に、何が起こるかを予想する。外れたところが、まだ分かっていないところ。
- 「壊してみる」は飛ばさない。運用で必要になるのは、動かないときに調べる力のほう。
- 最後の確認問題に、何も見ずに答えられたら次へ進む。

## 単元

| # | 単元 | できるようになること | homelab での出番 |
| --- | --- | --- | --- |
| 1 | [コンテナ](01_container.md) | イメージを作って動かす | blog の Dockerfile |
| 2 | [クラスタと kubectl](02_cluster.md) | minikube で練習用クラスタを作り、中を覗く | ミニ PC の k3s |
| 3 | [Pod と Deployment](03_deployment.md) | アプリを動かし、更新し、戻す | blog のリリース |
| 4 | [Service と DNS](04_service.md) | Pod に安定した宛先でつなぐ | cloudflared → blog |
| 5 | [ConfigMap と Secret](05_config.md) | 設定と秘密の値を外から渡す | Tunnel のトークン |
| 6 | [ヘルスチェックとデバッグ](06_debug.md) | 動かない原因を順に絞り込む | 障害対応 |
| 7 | [セキュリティ](07_security.md) | 権限と通信を必要な分だけに絞る | NetworkPolicy |
| 8 | [ストレージ](08_storage.md) | Pod が消えてもデータを残す | Vaultwarden のデータ |
| 9 | [homelab を読み解く](09_homelab.md) | このリポジトリを読み、変更を反映する | 全部 |
| 10 | [Flux と GitOps](10_flux.md) | Git の変更が自動で反映される仕組みを知り、止まったら調べる | 普段のデプロイ |

6まで終えると、[日常の運用と障害対応](../guide/operations.md)の大半の意味が分かる。

## 全体像

今は分からなくてよい。単元を終えるたびに戻ってくると、分かる場所が増えていく。

```mermaid
flowchart TB
  Y[マニフェスト / YAML] -->|kubectl apply| A[API サーバー]
  A --> D[Deployment]
  D -->|作って数を保つ| P1[Pod]
  D --> P2[Pod]
  S[Service] -->|ラベルで見つけて届ける| P1
  S --> P2
  C[ConfigMap / Secret] -.->|設定を渡す| P1
  V[PVC] -.->|データを残す| P1
  N[NetworkPolicy] -.->|通信を絞る| P1
```

## 教材の環境

2026-12-25に、次の版で演習を確認した。Kubernetes は本番の k3s（v1.37.4+k3s1）と同じ1.37系に揃えてある。

| ツール | 版 |
| --- | --- |
| minikube | v1.39.0（docker ドライバー、containerd） |
| Kubernetes（練習用クラスタ） | v1.37.0 |
| kubectl | v1.38.0 |
| Flux（10で使う） | v2.10.2 |

## 調べ方

迷ったら公式ドキュメントに戻る。ブログは手順をなぞるより、考え方をつかむために読む。古い記事の `apiVersion` や版は、そのまま写さない。

### 公式の資料

| 資料 | 使いどころ |
| --- | --- |
| [Kubernetes Basics](https://kubernetes.io/docs/tutorials/kubernetes-basics/) | 公式の入門で、これも minikube を使う。作成、デプロイ、公開、スケール、更新の6段階。2〜4の復習になる |
| [Kubernetes の概念](https://kubernetes.io/ja/docs/concepts/) | 用語の意味を確かめる。日本語版は更新が遅れることがあるので、食い違ったら英語版を見る |
| [minikube Handbook](https://minikube.sigs.k8s.io/docs/handbook/) | 練習用クラスタの操作で困ったとき |
| [K3s のドキュメント](https://docs.k3s.io/) | 本番の k3s に固有のこと |
| [kubectl Quick Reference](https://kubernetes.io/docs/reference/kubectl/quick-reference/) | コマンドを思い出す |
| `kubectl explain` | ターミナルで項目の意味を引く（2で使う） |

### 記事

| 資料 | 特徴 |
| --- | --- |
| [体験しながら理解する！Kubernetes の基本](https://zenn.dev/yokan/articles/k8s-onboarding) | 理論が少なく、まず動かす構成。3と4の別解として |
| [Kubernetes、全部さわる（前編）](https://zenn.dev/mrmtsntr/articles/k8s-all-in-one-part1) | コンテナの仕組みから図つきで進む。1〜4をもう一段深く |
| [A visual guide on troubleshooting Kubernetes deployments](https://learnkube.com/troubleshooting-deployments)（英語） | 原因の絞り込み方の図が優れている。Ingress の節は ingress-nginx が前提で古い |
| [CrashLoopBackOff のトラブルシューティング](https://docs.cloud.google.com/kubernetes-engine/docs/troubleshooting/crashloopbackoff-events?hl=ja) | GKE 向けだが、終了コードから原因を分ける考え方は k3s でも使える |
| [Kubernetes Network Policy Recipes](https://github.com/ahmetb/kubernetes-network-policy-recipes)（英語） | NetworkPolicy の例集。7の後に |
| [SRE として入社する前に自宅に Kubernetes 環境を作ってみた](https://tech.codmon.com/entry/2026/12/18/090000) | k3s、GHCR、Cloudflare Tunnel という近い構成の実例。9の後に |
