# Vaultwardenのセットアップ手順

自分だけが使うパスワードマネージャーを、Tailscale経由で動かす。考え方は [architecture.md](../design/architecture.md#パスワードマネージャーvaultwarden) を参照。

**6章の復元の確認が終わるまで、本物のパスワードを入れない。**

コマンドは、書いていなければMacで、リポジトリの直下で実行する。[Tailscale](./setup.md#9-外から管理できるようにするtailscale)と[Flux](./flux.md)の導入が終わっていること。

## 仕組み

```mermaid
flowchart LR
  A[自分の端末] -->|Tailscale / HTTPS| T[tailscale serve]
  subgraph M[ミニPC]
    T -->|127.0.0.1:8222| V[Vaultwarden]
    V --- D[(永続ボリューム)]
    D --> B[毎日4時のバックアップ]
  end
  B -->|暗号化して送る| R[Cloudflare R2]
```

- ポート8222はミニPCの中からしか開けない。LANからもインターネットからも届かない。
- Vaultwardenから外への通信は遮断している。そのため、サイトのアイコンは表示されず、スマホへのプッシュ同期も使えない。
- バックアップは、データベース、添付ファイル、Send、署名用の鍵をまとめて、resticで暗号化する。日次7個、週次5個、月次12個を残す。

## 1. R2を用意する

1. CloudflareのダッシュボードでR2を有効にし、`vaultwarden-backup` というバケットを作る。公開はしない。
2. R2の **API Tokens → Manage** で、権限が **Object Read & Write**、対象が `vaultwarden-backup` だけのトークンを作る。
3. 表示された Access Key ID と Secret Access Key、それにアカウントIDを控える。Secret Access Keyは二度と表示されない。

## 2. Tailscaleで公開する

1. [管理画面のDNS](https://login.tailscale.com/admin/dns)で、MagicDNSとHTTPS Certificatesを有効にする。証明書を取ると、`homelab.<tailnet名>.ts.net` という名前は公開の記録に残る。
2. ミニPCで実行する。再起動しても設定は残る。

   ```sh
   sudo tailscale serve --bg 8222
   tailscale serve status
   ```

表示された `https://homelab.<tailnet名>.ts.net` が、VaultwardenのURLになる。**`tailscale funnel` は使わない。** インターネットに公開される。

## 3. Secretを登録する

`main` にマージする前に済ませる。先にマージしても、登録すれば動き出す。

```sh
export KUBECONFIG=~/.kube/homelab.yaml
kubectl apply -f apps/vaultwarden/namespace.yaml
kubectl -n vaultwarden create secret generic vaultwarden \
  --from-literal=domain=https://homelab.<tailnet名>.ts.net
```

バックアップの暗号化パスワードを作る。**紙など、Vaultwardenの外の2か所以上に控える。** なくすと、バックアップがあっても復元できない。

```sh
openssl rand -base64 32
```

次を1行ずつ実行し、聞かれた値を貼り付ける。入力は画面にも履歴にも残らない。

```sh
read -rs "ACCOUNT?アカウントID: "
read -rs "KEY_ID?Access Key ID: "
read -rs "SECRET?Secret Access Key: "
read -rs "RPASS?暗号化パスワード: "
printf 'RESTIC_REPOSITORY=s3:https://%s.r2.cloudflarestorage.com/vaultwarden-backup\nAWS_ACCESS_KEY_ID=%s\nAWS_SECRET_ACCESS_KEY=%s\nRESTIC_PASSWORD=%s\n' \
  "$ACCOUNT" "$KEY_ID" "$SECRET" "$RPASS" |
  kubectl -n vaultwarden create secret generic vaultwarden-backup --from-env-file=/dev/stdin
unset ACCOUNT KEY_ID SECRET RPASS
```

## 4. 動かす

`main` にマージすると、Fluxが反映する。

```sh
flux reconcile kustomization flux-system --with-source
flux get kustomizations
kubectl -n vaultwarden get pod,pvc
```

TailscaleをオンにしたMacで、2章のURLを開く。オフにすると開けないことも確かめる。

## 5. アカウントを作る

新規登録は普段は閉じている。自分の分を作る間だけ開ける。

```sh
kubectl -n vaultwarden set env deploy/vaultwarden SIGNUPS_ALLOWED=true
```

URLを開いて登録する。Fluxが10分以内に設定を元に戻すので、途中で閉じたらもう一度開ける。終わったら、待たずに閉じる。

```sh
flux reconcile kustomization vaultwarden
curl -s https://homelab.<tailnet名>.ts.net/api/config | grep -o '"disableUserRegistration":[a-z]*'
```

`true` と出れば、登録は閉じている。マスターパスワードも、Vaultwardenの外に控える。2段階認証も有効にし、リカバリーコードを控える。

## 6. バックアップと復元を確かめる

テスト用の項目を1つ保存してから、バックアップを手で動かす。

```sh
kubectl -n vaultwarden create job --from=cronjob/backup backup-test
kubectl -n vaultwarden wait --for=condition=complete job/backup-test --timeout=5m
kubectl -n vaultwarden logs job/backup-test -c restic
kubectl -n vaultwarden delete job backup-test
```

`no errors were found` と出れば成功。**テスト用の項目を画面から完全に削除し**、次の「復元する」を行う。項目が戻れば合格。

合格したら本物のデータを移し、しばらくは本家Bitwardenと併用する。

## 復元する

最新のバックアップに戻す。今のデータは消さず、`/data/before-restore-<日時>/` に移す。

```sh
flux suspend kustomization vaultwarden
kubectl -n vaultwarden scale deploy/vaultwarden --replicas=0
kubectl -n vaultwarden wait --for=delete pod -l app=vaultwarden --timeout=1m
kubectl apply -f apps/vaultwarden/restore/job.yaml
kubectl -n vaultwarden wait --for=condition=complete job/restore --timeout=5m
kubectl -n vaultwarden logs job/restore
kubectl -n vaultwarden delete job restore
flux resume kustomization vaultwarden
kubectl -n vaultwarden scale deploy/vaultwarden --replicas=1
```

古い時点に戻すときは、`job.yaml` の `latest` をスナップショットのIDに変える。IDはバックアップのログに出る。

ミニPCごと作り直したときは、2章と3章を**同じ暗号化パスワードで**行い、Vaultwardenが動いてから復元する。毎日4時のバックアップより前に復元を終える。

## 普段の確認

月に1回は見る。バックアップが失敗しても、通知は来ない。

```sh
kubectl -n vaultwarden get cronjob backup   # LAST SCHEDULE が24時間以内
kubectl -n vaultwarden get job              # 直近が Complete
```

更新するときは、手でバックアップを取ってから、`vaultwarden.yaml` と `backup.yaml` の両方のイメージのタグを同じ版にする。更新でデータベースの形が変わることがあり、タグを戻すだけでは前の版に戻せない場合がある。

## 参考資料

- [Vaultwarden: Backing up your vault](https://github.com/dani-garcia/vaultwarden/wiki/Backing-up-your-vault)
- [Tailscale: serve](https://tailscale.com/docs/reference/tailscale-cli/serve)
- [Cloudflare R2: Authentication](https://developers.cloudflare.com/r2/api/tokens/)
