# 2. クラスタとkubectl

## ゴール

- Mac上に練習用のクラスタを作り、消せる。
- 「望ましい状態」を渡すという、Kubernetesの考え方を説明できる。
- `kubectl` で今つないでいるクラスタを確かめられる。

## 考え方

### 望ましい状態を渡す

Dockerでは「起動しろ」「止めろ」と**操作**を命令した。Kubernetesには「これが2つ動いている状態にして」と**結果**を渡す。

エアコンの温度設定に似ている。25度と決めれば、エアコンが室温を見て、暖めたり冷やしたりし続ける。Kubernetesも、望ましい状態（spec）と今の状態（status）を見比べ、差があれば埋め続ける。この繰り返しを**調整ループ**（reconciliation）と呼ぶ。

以降の単元で出てくる動きは、ほぼこの考え方で説明できる。

### クラスタの中身

Kubernetesを動かすマシンの集まりを**クラスタ**、1台1台を**ノード**と呼ぶ。

```mermaid
flowchart LR
  K[kubectl / Mac] --> A
  subgraph CP[コントロールプレーン = 頭脳]
    A[APIサーバー] --- DB[(データストア)]
    A --- S[スケジューラー]
    A --- C[コントローラー]
  end
  subgraph W[ノード = 手足]
    L[kubelet] --> R[コンテナランタイム]
    R --> P[コンテナ]
  end
  L <--> A
```

| 部品 | 役割 |
| --- | --- |
| APIサーバー | 唯一の窓口。`kubectl` も他の部品も、ここを通してやり取りする |
| データストア | 望ましい状態と今の状態を保存する。標準はetcd、このhomelabのk3sはSQLite |
| スケジューラー | 新しいPodを、どのノードで動かすか決める |
| コントローラー | 調整ループを回し、状態の差を埋める |
| kubelet | 各ノードで、割り当てられたコンテナを実際に動かし、見張る |
| コンテナランタイム | コンテナを起動する。k3sではcontainerd |

### Kubernetes、k3s、k3d

- **Kubernetes**: 仕組みそのもの。
- **k3s**: Kubernetesを軽くまとめた配布版。上の部品の多くが1つのプログラムに入っている。ミニPCで使う。
- **k3d**: k3sをDockerコンテナの中で動かす道具。練習に使う。

公式の入門ではminikubeやkindが使われる。ここでは、本番と同じk3sで練習するためにk3dを使う。基本の `kubectl` 操作は、どれでも変わらない。

## 手を動かす

### 道具を入れる

```sh
brew install k3d kubernetes-cli
which kubectl
kubectl version --client
```

`which` が `/usr/local/bin/kubectl` を指したら、Docker Desktop付属の古い版が使われている。`kubectl` は、**クラスタの版との差が前後1つ（マイナーバージョン）まで**しかサポートされない。クラスタは1.37なので、1.36〜1.38が要る。

その場合は、`~/.zshrc` の最後に次の行を足し、ターミナルを開き直す。

```zsh
export PATH="/opt/homebrew/bin:$PATH"
```

### クラスタを作る

```sh
unset KUBECONFIG
k3d cluster create study --image rancher/k3s:v1.37.4-k3s1 --agents 1 --k3s-arg '--disable=traefik@server:*' --k3s-arg '--disable=servicelb@server:*'
```

- `unset KUBECONFIG` は、練習用の接続情報が本番用のファイルに混ざるのを防ぐ。
- 本番と同じく、Traefikとservicelbを外している。
- 本番は1台だが、練習では `--agents 1` で2台にし、Podが分かれて動く様子を見る。

```sh
kubectl get nodes
docker ps --filter name=k3d-study
```

ノード2台の正体は、Dockerコンテナ。1で作ったイメージを、クラスタに読み込ませておく。

```sh
k3d image import hello:1 hello:2 -c study
```

### つなぎ先を確かめる

`kubectl` は**コンテキスト**を見て、どのクラスタに命令するかを決める。

```sh
kubectl config current-context
kubectl config get-contexts
```

`k3d-study` なら練習用。**変更や削除の前に、つなぎ先を見る癖をつける。** 本番と練習を取り違える事故は、これで防げる。

### 中を覗く

```sh
kubectl get namespaces
kubectl get pods -n kube-system
kubectl get pods -A
```

**名前空間**（Namespace）は、1つのクラスタの中を区切る仕切り。何も指定しなければ `default` が使われる。`kube-system` には、クラスタ自身の部品がいる。

| 名前 | 役割 |
| --- | --- |
| coredns | クラスタ内の名前解決（4） |
| local-path-provisioner | データの置き場を用意する（8） |
| metrics-server | CPUとメモリの使用量を集める（6） |

`helm-install-…` があれば、初期設定をして終わる処理なので、`Completed` で正常。APIサーバーなどが見当たらないのは、k3sではPodではなくk3s本体の中で動くため。

### 基本のコマンド

`kubectl <動詞> <種類> <名前>` の形で覚える。

| やりたいこと | コマンド |
| --- | --- |
| 一覧を見る | `kubectl get <種類>` |
| 詳しい状態と、起きた出来事を見る | `kubectl describe <種類> <名前>` |
| 保存されている全情報を見る | `kubectl get <種類> <名前> -o yaml` |
| YAMLの内容を反映する | `kubectl apply -f <ファイル>` |
| 消す | `kubectl delete <種類> <名前>` |
| 項目の意味を調べる | `kubectl explain <種類>.<項目>` |

試しに、ノードを詳しく見る。

```sh
kubectl describe node k3d-study-agent-0
kubectl explain pod.spec.containers.image
```

### マニフェストの形

Kubernetesに渡すYAMLを**マニフェスト**と呼ぶ。どの種類も、ほぼ同じ形をしている。

```text
apiVersion: v1        どのAPIの、どの版か
kind: Namespace       何の種類か
metadata:             名前やラベル
  name: playground
spec: ...             望ましい状態（ない種類もある）
```

一番小さいものを作ってみる。

```yaml
# namespace.yaml
apiVersion: v1
kind: Namespace
metadata:
  name: playground
```

```sh
kubectl apply -f namespace.yaml
kubectl apply -f namespace.yaml
kubectl get namespace playground
kubectl delete -f namespace.yaml
```

2回目の `apply` は `unchanged` になる。「作れ」ではなく「この状態にして」と頼んでいるので、もうその状態なら何も起こらない。**同じものを何度適用しても安全**なのは、このため。

## 壊してみる

ノードを1台止める。

```sh
docker stop k3d-study-agent-0
kubectl get nodes
```

すぐには変わらない。1分ほど待ってもう一度見ると、`NotReady` になる。kubeletからの連絡が途絶えて、初めて異常と判断するため。

```sh
docker start k3d-study-agent-0
kubectl get nodes
```

しばらくすると `Ready` に戻る。

## 片付けと再開

```sh
k3d cluster stop study
k3d cluster start study
```

消すときは `k3d cluster delete study`。作り直したら `k3d image import` もやり直す。

**おかしくなったら、直さずに作り直してよい。** 作り直せるのは、マニフェストがファイルに残っているから。本番のhomelabも、同じ方針で設計している。

## homelabでは

- 本番はミニPC1台が、頭脳と手足を兼ねる。だからミニPCが止まれば、すべて止まる。
- 本番につなぐときは、[セットアップ手順](../guide/setup.md#4-k3sを入れる)で `~/.kube/homelab.yaml` を作り、`KUBECONFIG` で切り替える。k3sが作る接続情報のコンテキスト名は `default`。
- この接続情報は、クラスタの管理者権限そのもの。だからGitに入れない。

## 確認問題

1. 「操作を命令する」と「望ましい状態を渡す」の違いは？
2. `kubectl` が直接話す相手は、どの部品？
3. 何かを消す前に、必ず打つコマンドは？

<details>
<summary>答え</summary>

1. 前者は、実行した後のことに関知しない。後者は、状態がずれるたびにKubernetesが直し続ける。
2. APIサーバー。
3. `kubectl config current-context`。

</details>

## もっと知りたいとき

- [Kubernetes Components](https://kubernetes.io/docs/concepts/overview/components/)
- [Controllers](https://kubernetes.io/docs/concepts/architecture/controller/)
- [Version Skew Policy](https://kubernetes.io/releases/version-skew-policy/)
- [K3s: Architecture](https://docs.k3s.io/architecture)
- [k3d](https://k3d.io/stable/)

前: [1. コンテナ](1_container.md) / 次: [3. PodとDeployment](3_deployment.md)
