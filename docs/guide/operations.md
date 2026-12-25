# 日常の運用と障害対応

最終更新: 2026-12-26

コマンドは、書いていなければMacで、リポジトリの直下で実行する。`<user>` はミニPCのユーザー名。

## つなぐ

MacのTailscaleをオンにする。自宅でも外でも同じ。

```sh
export KUBECONFIG=~/.kube/homelab.yaml
kubectl get nodes
ssh <user>@homelab
```

`homelab.yaml` はクラスタの管理者権限を持つ。**Gitに入れない。**

## 状態を見る

```sh
flux get kustomizations   # すべて READY True
kubectl get pod -A        # Running か Completed
kubectl top node
kubectl top pod -A
```

月に1回は、[Vaultwardenのバックアップ](./vaultwarden.md#バックアップを確認する)も見る。

## 設定を変える

`main` にマージすると、Fluxが自動で反映する。

- 手で `kubectl apply` や `kubectl edit` をしても、Gitの内容に戻される。
- Gitから消したものは、クラスタからも消える。ただし、`cloudflared` と `vaultwarden` の名前空間、Vaultwardenの永続ボリュームは残る。
- アプリを足すときは、`apps/` にマニフェストを、`clusters/homelab/` にFluxの `Kustomization` を置く。

| やりたいこと | コマンド |
| --- | --- |
| 待たずに反映する | `flux reconcile kustomization <名前> --with-source` |
| 自動の反映を止める | `flux suspend kustomization <名前>` |
| 再開する | `flux resume kustomization <名前>` |
| 失敗の原因を見る | `flux events` と `flux logs --level=error` |

`<名前>` は `blog-production`、`blog-staging`、`cloudflared`、`vaultwarden` のどれか。

## blogをリリースする

1. blogのPRをマージする。しばらくするとstagingに反映される。
2. `https://staging.ktsu2i.dev` で確認する。
3. homelabに自動で作られた `chore: release blog ... to production` のPRをマージする。
4. `https://ktsu2i.dev` で確認する。

| やりたいこと | コマンド |
| --- | --- |
| イメージの自動更新の状態を見る | `flux get images all` |
| 新しいイメージをすぐに探す | `flux reconcile image repository blog` |
| stagingの自動更新を止める | `flux suspend image update blog-staging` |
| stagingの自動更新を再開する | `flux resume image update blog-staging` |

### 前の版に戻す

- **本番:** リリースのPRをRevertしてマージする。
- **staging:** 自動更新を止めてから、`apps/blog/staging/kustomization.yaml` のタグを戻してマージする。

## 更新する

| 対象 | 方法 |
| --- | --- |
| Debian | セキュリティ更新は自動。`/var/run/reboot-required` があれば再起動する |
| k3s | 下の手順 |
| cloudflared | `apps/cloudflared/cloudflared.yaml` のタグを変えてマージする |
| Vaultwarden | [Vaultwardenの運用](./vaultwarden.md#更新する) |

### k3s

[Vaultwardenのバックアップ](./vaultwarden.md#手でバックアップを取る)を取り、[リリースノート](https://github.com/k3s-io/k3s/releases)を読んでから行う。マイナーバージョンは1つずつ上げる。

ミニPC:

```sh
curl -sfL https://get.k3s.io | INSTALL_K3S_VERSION=<新しい版> sh -
sudo k3s kubectl get nodes
```

終わったら、`nodes/homelab/config.yaml` と [architecture.md](../design/architecture.md#使っているもの) の版も直す。

## 再起動と停止

ミニPC:

```sh
sudo reboot      # 再起動
sudo poweroff    # 停止
```

起動すれば、アプリは自動で復帰する。長く家を空ける前に、ミニPCの電源と有線LAN、Tailscaleでつながることを確かめる。

## 困ったとき

| 症状 | 見るところ |
| --- | --- |
| `homelab` につながらない | MacのTailscaleがオンか。[管理画面](https://login.tailscale.com/admin/machines)で `homelab` がオンラインか。自宅なら `ssh <user>@homelab.local` を試す |
| `kubectl` で `k3s.yaml: permission denied` と出る | ミニPCの中で実行している。Macで実行する |
| ノードが `Ready` にならない | ミニPCで `sudo journalctl -u k3s -n 100` |
| Podが動かない | `kubectl -n <名前空間> describe pod` と `kubectl -n <名前空間> logs deploy/<名前>` |
| blogが見られない | blogとcloudflaredのPodが `Ready` か。`kubectl -n cloudflared logs deploy/cloudflared` |
| blogが502になる | blogのPodが `Ready` か。[Tunnelの転送先](../design/blog.md#配信)が正しいか |
| Podが `CreateContainerConfigError` になる | [手で登録したSecret](../design/architecture.md#gitにない設定)があるか |
| マージしても反映されない | `flux get sources git` と `flux get kustomizations` の `REVISION` と `MESSAGE` |
| stagingが更新されない | `flux get images all`。blogのCIが成功しているか |
| FluxがGitHubの認証で失敗する | 下の手順でデプロイキーを作り直す |

### Fluxのデプロイキーを作り直す

デプロイキーは、登録に使った `gh` のトークンを取り消すと無効になる。

```sh
kubectl -n flux-system delete secret flux-system
GITHUB_TOKEN=$(gh auth token) flux bootstrap github \
  --token-auth=false \
  --owner=ktsu2i --repository=homelab --personal \
  --branch=main --path=clusters/homelab \
  --components-extra=image-reflector-controller,image-automation-controller \
  --read-write-key
git pull
```
