# 日常の運用と障害対応

最終更新: 2026-12-30

コマンドは、書いていなければ Mac で、リポジトリの直下で実行する。`<user>` はミニ PC のユーザー名。

## つなぐ

Mac の Tailscale をオンにする。自宅でも外でも同じ。

```sh
kubectl get nodes
ssh <user>@homelab
```

`homelab.yaml` はクラスタの管理者権限を持つ。**Git に入れない。**

## 状態を見る

```sh
flux get kustomizations   # すべて READY True
kubectl get pod -A        # Running か Completed
kubectl top node
kubectl top pod -A
```

過去の状態は、Grafana Cloud の Explore で見る。何を送っているかは[メトリクスとログ](../design/architecture.md#メトリクスとログ)を参照。

| 見たいもの | データソース | クエリ |
| --- | --- | --- |
| ミニ PC の CPU 使用率 | メトリクス | `rate(container_cpu_usage_seconds_total{pod=""}[5m]) / on(instance) machine_cpu_cores` |
| コンテナごとのメモリ | メトリクス | `container_memory_working_set_bytes{container!=""}` |
| コンテナの再起動 | メトリクス | `changes(container_start_time_seconds{container!=""}[1h])` |
| cloudflared のログ | ログ | `{job="pods", namespace="cloudflared"}` |
| 異常を知らせるイベント | ログ | `{job="events"} \|= "type=Warning"` |

月に1回は、[Vaultwarden のバックアップ](./vaultwarden.md#バックアップを確認する)も見る。

## 設定を変える

`main` にマージすると、Flux が自動で反映する。

- 手で `kubectl apply` や `kubectl edit` をしても、Git の内容に戻される。
- Git から消したものは、クラスタからも消える。ただし、`cloudflared` と `vaultwarden` の名前空間、Vaultwarden の永続ボリュームは残る。AdGuard Home は設定も消える。
- アプリを足すときは、`apps/` にマニフェストを、`clusters/homelab/` に Flux の `Kustomization` を置く。

| やりたいこと | コマンド |
| --- | --- |
| 待たずに反映する | `flux reconcile kustomization <名前> --with-source` |
| 自動の反映を止める | `flux suspend kustomization <名前>` |
| 再開する | `flux resume kustomization <名前>` |
| 失敗の原因を見る | `flux events` と `flux logs --level=error` |

`<名前>` は `adguard`、`alloy`、`blog-production`、`blog-staging`、`cloudflared`、`vaultwarden` のどれか。

## Secret を変える

値は SOPS で暗号化して Git に置く。編集には、Mac にある age の秘密鍵を使う。

```sh
mise exec -- sops edit apps/cloudflared/tunnel-token.sops.yaml
```

エディタには復号した値が出る。保存すると暗号化されるので、PR にしてマージする。環境変数は Pod の起動時に決まるため、反映されたら使っている Pod を作り直す。

```sh
kubectl -n alloy rollout restart deploy/alloy
kubectl -n cloudflared rollout restart deploy/cloudflared
kubectl -n vaultwarden rollout restart deploy/vaultwarden
```

バックアップ用の Secret は、次のバックアップから使われるので、作り直しはいらない。

Secret を足すときは、`mise exec -- sops edit apps/<アプリ>/<名前>.sops.yaml` で作り、`kustomization.yaml` の `resources` に足す。アプリの Flux の `Kustomization` に `decryption` がなければ、それも足す。

### age の秘密鍵を登録する

ミニ PC を作り直したときは、Flux がアプリを反映する前に登録する。

```sh
kubectl -n flux-system create secret generic sops-age \
  --from-file=age.agekey="$HOME/Library/Application Support/sops/age/keys.txt"
```

## Cloudflare、GitHub、Grafana Cloud の設定を変える

Terraform で管理しているものは、それぞれの画面では変えない。Grafana の通知先と通知ポリシーは、Grafana の画面で変える。

1. `infra/cloudflare`、`infra/github`、`infra/grafana` のどれかを変えて PR を作る。
2. PR のコメントで `plan` を読む。コメントは push のたびに更新される。同じ内容は GitHub Actions の `Terraform` の Summary にも出る。
3. マージすると `apply` される。**マージが承認を兼ねる。**

- `main` で削除か作り直しを含む `plan` が出ると、`apply` の前に止まる。意図したものなら `gh workflow run terraform.yaml -f allow_destroy=true` で実行する。
- PR の `plan` は state をロックしない。`apply` と重なると古い内容が出ることがあるので、そのときは再実行する。
- GitHub の PR の `plan` は、実際の設定ではなく state と比べる。画面で変えた差分は PR には出ず、`main` の `plan` に出て、そのまま `apply` で元に戻る。
- `TERRAFORM_GITHUB_TOKEN` の期限が切れると、GitHub の `apply` が失敗する。作り直して Environment `terraform-apply` に登録する。
- `apply` が途中で失敗したら、原因を直して `gh workflow run terraform.yaml` で再実行する。
- `plan` に出る自宅の IP アドレス（`origin_ip`）は、ログ、Summary、PR のコメントで伏せる。GitHub の自動のマスクは PR のコメントに効かないので、伏せたい値が増えたら `terraform.yaml` の `TFCMT_MASKS` に足す。
- state には秘密の値が入ることがある。`homelab-tfstate` は公開しない。

## blog をリリースする

1. blog の PR をマージする。しばらくすると staging に反映される。
2. `https://staging.ktsu2i.dev` で確認する。
3. homelab に自動で作られた `chore: release blog ... to production` の PR をマージする。
4. `https://ktsu2i.dev` で確認する。

| やりたいこと | コマンド |
| --- | --- |
| イメージの自動更新の状態を見る | `flux get images all` |
| 新しいイメージをすぐに探す | `flux reconcile image repository blog` |
| staging の自動更新を止める | `flux suspend image update blog-staging` |
| staging の自動更新を再開する | `flux resume image update blog-staging` |

### 前の版に戻す

- **本番:** リリースの PR を Revert してマージする。
- **staging:** 自動更新を止めてから、`apps/blog/staging/kustomization.yaml` のタグを戻してマージする。

## 更新する

| 対象 | 方法 |
| --- | --- |
| Debian | セキュリティ更新は自動。`/var/run/reboot-required` があれば再起動する |
| k3s | 下の手順 |
| cloudflared | `apps/cloudflared/cloudflared.yaml` のタグを変えてマージする |
| Vaultwarden | [Vaultwarden の運用](./vaultwarden.md#更新する) |
| AdGuard Home | [AdGuard Home の運用](./adguard.md#更新する) |
| Alloy | `apps/alloy/alloy.yaml` のタグを変えてマージする |

### k3s

[Vaultwarden のバックアップ](./vaultwarden.md#手でバックアップを取る)を取り、[リリースノート](https://github.com/k3s-io/k3s/releases)を読んでから行う。マイナーバージョンは1つずつ上げる。

ミニ PC:

```sh
curl -sfL https://get.k3s.io | INSTALL_K3S_VERSION=<新しい版> sh -
sudo k3s kubectl get nodes
```

終わったら、`infra/nodes/homelab/config.yaml` と [architecture.md](../design/architecture.md#使っているもの) の版も直す。

## 再起動と停止

ミニ PC:

```sh
sudo reboot      # 再起動
sudo poweroff    # 停止
```

起動すれば、アプリは自動で復帰する。長く家を空ける前に、ミニ PC の電源と有線 LAN、Tailscale でつながることを確かめる。

## 困ったとき

| 症状 | 見るところ |
| --- | --- |
| `homelab` につながらない | Mac の Tailscale がオンか。[管理画面](https://login.tailscale.com/admin/machines)で `homelab` がオンラインか。自宅なら `ssh <user>@homelab.local` を試す |
| Tailscale をオンにするとネットが使えない | [AdGuard Home の運用](./adguard.md#端末でネットが使えないとき) |
| `kubectl` で `k3s.yaml: permission denied` と出る | ミニ PC の中で実行している。Mac で実行する |
| ノードが `Ready` にならない | ミニ PC で `sudo journalctl -u k3s -n 100` |
| Pod が動かない | `kubectl -n <名前空間> describe pod` と `kubectl -n <名前空間> logs deploy/<名前>` |
| blog が見られない | blog と cloudflared の Pod が `Ready` か。`kubectl -n cloudflared logs deploy/cloudflared` |
| blog が502か530になる | [監視の通知が来たとき](#監視の通知が来たとき)の手順。Pod とリンクが正常なら、[Tunnel の転送先](../design/blog.md#配信)が正しいか |
| Pod が `CreateContainerConfigError` になる | [Secret](../design/architecture.md#シークレット) があるか。`flux get kustomizations` に復号の失敗が出ていないか |
| マージしても反映されない | `flux get sources git` と `flux get kustomizations` の `REVISION` と `MESSAGE` |
| staging が更新されない | `flux get images all`。blog の CI が成功しているか |
| Grafana にメトリクスやログが届かない | `kubectl -n alloy logs deploy/alloy` に `level=error` が出ていないか。401 なら [Secret](#secret-を変える) の値を見直す |
| Flux が GitHub の認証で失敗する | 下の手順でデプロイキーを作り直す |

### 監視の通知が来たとき

メールの件名にあるアラートの名前で分ける。

| アラート | 見るところ |
| --- | --- |
| `ProbeFailedExecutionsTooHigh` | blog が見られない。下の手順 |
| `AlloyDataMissing` | `kubectl -n alloy get pod` と `kubectl -n alloy logs deploy/alloy`。`kubectl` がつながらなければ、下の手順の2から |
| `ContainerDown` | メールの `container` を見て、`kubectl -n <container> describe pod` と `kubectl -n <container> logs deploy/<container> --previous` |
| `DiskAlmostFull` | ミニ PC で `df -h` と `sudo du -xh --max-depth=2 /var/lib \| sort -h \| tail` |

blog が見られないとき:

1. `https://ktsu2i.dev` を開く。見られるなら、復旧のメールを待つ。
2. `kubectl get pod -A` で、blog と cloudflared の Pod が `Ready` か見る。`kubectl` がつながらなければ、ミニ PC の電源、有線 LAN、自宅の回線を疑う。
3. ミニ PC で、有線 LAN のリンクが切れていないか見る。

   ```sh
   sudo journalctl -k | grep -i "link is"
   ```

   `Down` が並んでいたら、LAN ケーブル、ルーターのポートの順に替える。リンクが数秒で戻っても、cloudflared が切断に気づくまでの数分は blog が見られない。
4. リンクが戻っているのに見られなければ、Tunnel を張り直す。

   ```sh
   kubectl -n cloudflared rollout restart deploy/cloudflared
   ```

### Flux のデプロイキーを作り直す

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
