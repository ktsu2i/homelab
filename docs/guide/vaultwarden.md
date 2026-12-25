# Vaultwarden の運用

最終更新: 2026-12-26

自分だけが使うパスワードマネージャー。Tailscale をオンにした端末で `https://homelab.<tailnet名>.ts.net` を開く。

コマンドは、書いていなければ Mac で、リポジトリの直下で実行する。

## 構成

```mermaid
flowchart LR
  A[自分の端末] -->|Tailscale / HTTPS| T[tailscale serve]
  subgraph M[ミニ PC]
    T -->|127.0.0.1:8222| V[Vaultwarden]
    V --- D[(永続ボリューム)]
    D --> B[毎日4時のバックアップ]
  end
  B -->|暗号化して送る| R[Cloudflare R2]
```

- LAN からもインターネットからも届かない。**`tailscale funnel` は使わない。** インターネットに公開される。
- Vaultwarden から外への通信は遮断している。サイトのアイコンと、スマホへのプッシュ同期は使えない。
- 新規登録は閉じている。
- データは SQLite で永続ボリュームに置く。Pod は1つだけ動かす。
- バックアップは、データベース、添付ファイル、Send、署名用の鍵を restic で暗号化する。日次7個、週次5個、月次12個を残す。
- マスターパスワード、2段階認証のリカバリーコード、バックアップの暗号化パスワードは、Vaultwarden の外に控える。**暗号化パスワードをなくすと、バックアップから復元できない。**

## バックアップを確認する

月に1回は見る。失敗しても通知は来ない。

```sh
kubectl -n vaultwarden get cronjob backup   # LAST SCHEDULE が24時間以内
kubectl -n vaultwarden get job              # 直近が Complete
```

## 手でバックアップを取る

```sh
kubectl -n vaultwarden create job --from=cronjob/backup backup-manual
kubectl -n vaultwarden wait --for=condition=complete job/backup-manual --timeout=5m
kubectl -n vaultwarden logs job/backup-manual -c restic
kubectl -n vaultwarden delete job backup-manual
```

`no errors were found` と出れば成功。

## 更新する

1. 手でバックアップを取る。
2. `apps/vaultwarden/vaultwarden.yaml` と `apps/vaultwarden/backup.yaml` のイメージのタグを、同じ版にしてマージする。
3. ログインできることを確かめる。

更新でデータベースの形が変わることがあり、タグを戻すだけでは前の版に戻せない場合がある。そのときはバックアップから復元する。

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

- 古い時点に戻すときは、`job.yaml` の `latest` をスナップショットの ID に変える。ID はバックアップのログに出る。
- ミニ PC を作り直したときは、[Git にない設定](../design/architecture.md#git-にない設定)を**同じ暗号化パスワードで**登録し、Vaultwarden が動いてから復元する。次の4時のバックアップより前に終える。
