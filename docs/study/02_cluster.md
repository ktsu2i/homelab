# 2. クラスタと kubectl

## ゴール

- Mac 上に練習用のクラスタを作り、消せる。
- 「望ましい状態」を渡すという、Kubernetes の考え方を説明できる。
- `kubectl` で今つないでいるクラスタを確かめられる。

## 考え方

### 望ましい状態を渡す

Docker では「起動しろ」「止めろ」と**操作**を命令した。Kubernetes には「これが2つ動いている状態にして」と**結果**を渡す。

エアコンの温度設定に似ている。25度と決めれば、エアコンが室温を見て、暖めたり冷やしたりし続ける。Kubernetes も、望ましい状態（spec）と今の状態（status）を見比べ、差があれば埋め続ける。この繰り返しを**調整ループ**（reconciliation）と呼ぶ。

以降の単元で出てくる動きは、ほぼこの考え方で説明できる。

### クラスタの中身

Kubernetes を動かすマシンの集まりを**クラスタ**、1台1台を**ノード**と呼ぶ。

```mermaid
flowchart LR
  K[kubectl / Mac] --> A
  subgraph CP[コントロールプレーン = 頭脳]
    A[API サーバー] --- DB[(データストア)]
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
| API サーバー | 唯一の窓口。`kubectl` も他の部品も、ここを通してやり取りする |
| データストア | 望ましい状態と今の状態を保存する。標準は etcd で、minikube も同じ。本番の k3s は SQLite |
| スケジューラー | 新しい Pod を、どのノードで動かすか決める |
| コントローラー | 調整ループを回し、状態の差を埋める |
| kubelet | 各ノードで、割り当てられたコンテナを実際に動かし、見張る |
| コンテナランタイム | コンテナを起動する。minikube も k3s も containerd |

### Kubernetes、minikube、k3s

- **Kubernetes**: 仕組みそのもの。
- **minikube**: 手元の PC に、学習や開発用のクラスタを作る道具。Kubernetes の公式の入門でも使われる。この教材の練習に使う。
- **k3s**: Kubernetes を軽くまとめた配布版。上の部品の多くが1つのプログラムに入っている。本番のミニ PC で使う。

どちらも中身は Kubernetes なので、`kubectl` の操作もマニフェストの書き方も同じ。minikube では上の部品が1つずつ Pod として見えるので、仕組みを学ぶのに向いている。本番との違いは、出てきたところで補い、[9](09_homelab.md#練習用クラスタと本番の違い)にまとめる。

## 手を動かす

### 道具を入れる

```sh
brew install minikube kubernetes-cli
minikube version
which kubectl
kubectl version --client
```

`kubectl` は、**クラスタの版との差が前後1つ（マイナーバージョン）まで**しかサポートされない。クラスタは1.37なので、`Client Version` が1.36〜1.38ならよい。

`which` が `/usr/local/bin/kubectl` を指したら、Docker Desktop 付属のものが使われている。範囲から外れていたら、`~/.zshrc` の最後に次の行を足し、ターミナルを開き直す。

```zsh
export PATH="/opt/homebrew/bin:$PATH"
```

### クラスタを作る

Docker Desktop を起動してから実行する。初回は、イメージの取得に数分かかる。

```sh
unset KUBECONFIG
minikube start -p study --driver=docker --kubernetes-version=v1.37.0 --nodes=2 --cpus=2 --memory=2200mb --cni=calico --addons=metrics-server,storage-provisioner-rancher
```

| 指定 | 意味 |
| --- | --- |
| `-p study` | クラスタの名前（プロファイル）。以降の `minikube` コマンドにも付ける |
| `--driver=docker` | ノードを、Docker コンテナとして動かす |
| `--kubernetes-version` | 本番と同じ1.37系に固定する |
| `--nodes=2` | 本番は1台だが、練習では2台にし、Pod が分かれて動く様子を見る |
| `--cpus` `--memory` | 1台あたりの上限。2台で約 4.4GB のメモリを使えるようにする |
| `--cni=calico` | Pod 同士をつなぐ部品。通信の制限（7）を確実に試せるよう、minikube の公式ドキュメントが案内する Calico にする |
| `--addons` | 使用量の計測（6）と、本番と同じ方式のデータの置き場（8）を足す |

`unset KUBECONFIG` は、練習用の接続情報が本番用のファイルに混ざるのを防ぐ。新しいターミナルは本番につながるので、**練習で使うターミナルでは、開くたびに実行する。**

```sh
kubectl wait --for=condition=Ready nodes --all --timeout=180s
kubectl get nodes
minikube status -p study
docker ps --filter name=study
```

`study` が頭脳を兼ねるノード、`study-m02` が手足だけのノード。どちらも正体は Docker コンテナ。`NotReady` のときは、準備が終わるまで少し待つ。

ノードの中の containerd は、Mac の Docker とイメージを共有しない。1で作ったイメージを、クラスタに読み込ませておく。

```sh
minikube image load hello:1 hello:2 -p study
minikube image ls -p study | grep hello
```

2台ともに入る。同じタグのまま中身を作り直したときも、もう一度 `load` する。

### つなぎ先を確かめる

`kubectl` は**コンテキスト**を見て、どのクラスタに命令するかを決める。

```sh
kubectl config current-context
kubectl config get-contexts
```

`study` なら練習用。minikube は、`-p` に付けた名前をそのままコンテキスト名にする。**変更や削除の前に、つなぎ先を見る癖をつける。** 本番と練習を取り違える事故は、これで防げる。

### 中を覗く

```sh
kubectl get namespaces
kubectl get pods -n kube-system
kubectl get pods -A
```

**名前空間**（Namespace）は、1つのクラスタの中を区切る仕切り。何も指定しなければ `default` が使われる。`kube-system` には、クラスタ自身の部品がいる。

| 名前 | 役割 |
| --- | --- |
| kube-apiserver、etcd、kube-scheduler、kube-controller-manager | 上の図の「頭脳」。順に API サーバー、データストア、スケジューラー、コントローラー |
| kube-proxy | 各ノードで、Service への通信を Pod に届ける（4） |
| coredns | クラスタ内の名前解決（4） |
| calico-node、calico-kube-controllers | Pod 同士の通信と、NetworkPolicy（7） |
| metrics-server | CPU とメモリの使用量を集める（6） |
| storage-provisioner | minikube 標準のデータの置き場。この教材では使わない |

`ContainerCreating` や `Init:…` は準備の途中。1分ほどで、すべて `Running` になる。

`local-path-storage` 名前空間の `local-path-provisioner` は、8で使うデータの置き場を用意する。

本番の k3s で同じコマンドを打つと、API サーバーなどは出てこない。Pod ではなく、k3s 本体の中で動くため。

### 基本のコマンド

`kubectl <動詞> <種類> <名前>` の形で覚える。

| やりたいこと | コマンド |
| --- | --- |
| 一覧を見る | `kubectl get <種類>` |
| 詳しい状態と、起きた出来事を見る | `kubectl describe <種類> <名前>` |
| 保存されている全情報を見る | `kubectl get <種類> <名前> -o yaml` |
| YAML の内容を反映する | `kubectl apply -f <ファイル>` |
| 消す | `kubectl delete <種類> <名前>` |
| 項目の意味を調べる | `kubectl explain <種類>.<項目>` |

試しに、ノードを詳しく見る。

```sh
kubectl describe node study-m02
kubectl explain pod.spec.containers.image
```

### マニフェストの形

Kubernetes に渡す YAML を**マニフェスト**と呼ぶ。どの種類も、ほぼ同じ形をしている。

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
minikube node stop study-m02 -p study
kubectl get nodes
```

すぐには変わらない。1分ほど待ってもう一度見ると、`NotReady` になる。kubelet からの連絡が途絶えて、初めて異常と判断するため。

```sh
minikube node start study-m02 -p study
kubectl get nodes
```

しばらくすると `Ready` に戻る。

## 片付けと再開

```sh
minikube stop -p study
minikube start -p study
```

`stop` してもクラスタの中身は残り、`start` で続きから始められる。2回目からは `-p study` だけでよく、最初の指定は覚えている。`stop` の間はコンテキストが外れ、`start` で `study` に戻る。再開した直後は、Pod が `Unknown` と出ることがある。1分ほど待てば `Running` に戻る。

消すときは `minikube delete -p study`。作り直すときは、最初の長い `minikube start` と `minikube image load` をやり直す。

**おかしくなったら、直さずに作り直してよい。** 作り直せるのは、マニフェストがファイルに残っているから。本番の homelab も、同じ方針で設計している。

## homelab では

- 本番はミニ PC 1台が、頭脳と手足を兼ねる。だからミニ PC が止まれば、すべて止まる。
- 本番につなぐときは、新しいターミナルを開く（[つなぐ](../guide/operations.md#つなぐ)）。k3s が作る接続情報のコンテキスト名は `default`。
- この接続情報は、クラスタの管理者権限そのもの。だから Git に入れない。

## 確認問題

1. 「操作を命令する」と「望ましい状態を渡す」の違いは？
2. `kubectl` が直接話す相手は、どの部品？
3. 何かを消す前に、必ず打つコマンドは？

<details>
<summary>答え</summary>

1. 前者は、実行した後のことに関知しない。後者は、状態がずれるたびに Kubernetes が直し続ける。
2. API サーバー。
3. `kubectl config current-context`。

</details>

## もっと知りたいとき

- [Kubernetes Components](https://kubernetes.io/docs/concepts/overview/components/)
- [Controllers](https://kubernetes.io/docs/concepts/architecture/controller/)
- [Version Skew Policy](https://kubernetes.io/releases/version-skew-policy/)
- [K3s: Architecture](https://docs.k3s.io/architecture)
- [minikube start](https://minikube.sigs.k8s.io/docs/start/)、[複数ノードの使い方](https://minikube.sigs.k8s.io/docs/tutorials/multi_node/)、[イメージの渡し方](https://minikube.sigs.k8s.io/docs/handbook/pushing/)
- [minikube: Troubleshooting](https://minikube.sigs.k8s.io/docs/handbook/troubleshooting/): `minikube start` が失敗したとき

前: [1. コンテナ](01_container.md) / 次: [3. Pod と Deployment](03_deployment.md)
