# 1. コンテナ

Kubernetesは「コンテナをたくさん、止めずに動かす」ための道具。まず、動かされる側のコンテナを知る。

## ゴール

- イメージとコンテナの違いを説明できる。
- 自分でイメージを作り、動かし、ログを見られる。
- Kubernetesが何を解決するのかを説明できる。

## 考え方

### コンテナが解決すること

「自分のMacでは動くのに、サーバーでは動かない」の多くは、OSやライブラリの違いから起こる。コンテナは、**アプリと、動かすのに必要なファイル一式をまとめて**運べるようにする。

| 言葉 | 意味 | 例えると |
| --- | --- | --- |
| Dockerfile | イメージの作り方を書いたファイル | レシピ |
| イメージ | アプリと必要なファイルをまとめた、変更しない塊 | 冷凍食品 |
| コンテナ | イメージから起動した、動いているプロセス | 温めて食卓に出したもの |
| レジストリ | イメージの置き場（Docker Hub、GHCRなど） | 倉庫 |

1つのイメージから、同じコンテナをいくつでも作れる。

### 仮想マシンとの違い

仮想マシンはOSを丸ごと動かす。コンテナは**ホストのLinuxカーネルを共有する、隔離されたプロセス**で、そのぶん軽く、すぐ起動する。

MacのカーネルはLinuxではないので、Docker Desktopは裏で小さなLinuxの仮想マシンを動かし、その中でコンテナを動かしている。

### コンテナは使い捨て

コンテナの中で変えたファイルは、コンテナを消すと失われる。直したいときは中をいじらず、**イメージを作り直して入れ替える**。この考え方は、Kubernetesでもそのまま続く。

## 手を動かす

### 準備

Docker Desktopを起動し、空き容量を確認する。

```sh
docker version
docker system df
docker run --rm busybox:1.37 df -h /
```

最後のコマンドの `Available` は、Docker用の仮想ディスクの空き。**10GBほど空けておく。** 2でminikubeが作るクラスタも、このディスクを使う（2台で約4GB）。足りないと、イメージもクラスタも作れない。

<details>
<summary>空きが足りないとき</summary>

`docker builder prune` は、ビルドのキャッシュだけを消す。次のビルドが遅くなるだけで、イメージやデータは残るので、最初に試すとよい。

`docker system prune -a` は、使っていないイメージと止まっているコンテナも消す。`--volumes` を付けると匿名ボリュームのデータまで消える。何が消えるか分からないうちは使わない。

</details>

作業用のフォルダを、リポジトリの外に作る。以降の単元もここで進める。

```sh
mkdir -p ~/k8s-study
cd ~/k8s-study
```

### イメージを作る

小さなWebサイトを作る。土台は、blogと同じ `nginx-unprivileged`（管理者権限なしで動くnginx）。3つのファイルを用意する。

```html
<!-- index.html -->
<h1>Hello v1</h1>
```

```nginx
# default.conf
server {
    listen 8080;
    root /usr/share/nginx/html;

    location = /whoami {
        default_type text/plain;
        return 200 "$hostname\n";
    }

    location = /healthz {
        return 204;
    }
}
```

`/whoami` は、応答したコンテナの名前を返す。4で「どれが応答したか」を見るのに使う。

```dockerfile
# Dockerfile
FROM nginxinc/nginx-unprivileged:stable-alpine
COPY default.conf /etc/nginx/conf.d/default.conf
COPY index.html /usr/share/nginx/html/index.html
```

`FROM` は土台のイメージ、`COPY` は手元のファイルを中に入れる命令。

```sh
docker build -t hello:1 .
docker image ls hello
```

`hello:1` の `1` は**タグ**で、版を表す。

### 動かす

```sh
docker run -d --name hello -p 8080:8080 hello:1
docker ps
curl localhost:8080
curl localhost:8080/whoami
docker logs hello
```

- `-d` は裏で動かす指定。
- 起動した直後は、応答がないことがある。1〜2秒待ってやり直す。
- `-p 8080:8080` は「Macの8080番を、コンテナの8080番につなぐ」。これがないと外から届かない。

中に入って見ることもできる。`exit` で抜ける。

```sh
docker exec -it hello sh
```

### 使い捨てを体験する

```sh
docker exec hello sh -c 'echo broken > /tmp/memo; cat /tmp/memo'
docker rm -f hello
docker run -d --name hello -p 8080:8080 hello:1
docker exec hello cat /tmp/memo
```

最後は `No such file or directory` になる。新しいコンテナは、イメージの状態から始まる。

### 2つ目の版を作る

`index.html` を `Hello v2` に変えて、別のタグで作る。3で更新の練習に使う。

```sh
sed -i '' 's/v1/v2/' index.html
docker build -t hello:2 .
docker image ls hello
docker rm -f hello
```

## 壊してみる

存在しないコマンドで起動する。

```sh
docker run --name broken hello:1 no-such-command
docker ps -a --filter name=broken
docker logs broken
docker rm broken
```

コンテナは、**中心のプロセスが終わると止まる**。`docker ps` は動いているものだけを出すので、止まったものは `-a` で探し、ログで理由を見る。この手順はKubernetesでもほぼ同じ。

## なぜKubernetesが要るのか

1台で1つ動かすだけなら、`docker run` で足りる。次のようなことを人の手でやり続けるのは難しい。

- 落ちたら起動し直す。
- 新しい版に、止めずに入れ替える。失敗したら戻す。
- 複数のコンテナに通信を振り分ける。
- 複数のサーバーの、空いているところで動かす。

Kubernetesは、これらを自動で行う。代わりに、覚えることが増える。blogを1つ配るだけなら必須ではなく、このhomelabでは**学ぶこと自体も目的**にしている。

## homelabでは

- blogのイメージも、nginxに静的ファイルを `COPY` しただけのもの。[blogリポジトリのDockerfile](https://github.com/ktsu2i/blog/blob/main/Dockerfile)を、もう読めるはず。
- タグにはコミットSHAを使い、`latest` は使わない。どの版が動いているかを、後から確実にたどるため。
- MacのCPUはarm64、ミニPCはamd64。**CPUの種類が違うと、そのままでは動かない。** だからCIで両方のイメージを作っている。

## 確認問題

1. イメージとコンテナの違いは？
2. 動いているコンテナの中でファイルを直した。何が問題？
3. `docker ps` に出てこない。次に何を見る？

<details>
<summary>答え</summary>

1. イメージは変更しないひな形。コンテナはそこから起動した、動いているプロセス。
2. コンテナを作り直すと消える。何を変えたかも残らない。イメージを作り直すのが正しい。
3. `docker ps -a` で止まっていないかを見て、`docker logs` で理由を調べる。

</details>

## もっと知りたいとき

- [Docker: Get started](https://docs.docker.com/get-started/)
- [Docker: Dockerfile reference](https://docs.docker.com/reference/dockerfile/)

次: [2. クラスタとkubectl](02_cluster.md)
