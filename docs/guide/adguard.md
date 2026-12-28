# AdGuard Home の運用

最終更新: 2026-12-28

広告やトラッカーのドメインを止める DNS サーバー。Tailscale をオンにした端末だけが使う。管理画面は `https://homelab.<tailnet名>.ts.net:8443`。

コマンドは、書いていなければ Mac で、リポジトリの直下で実行する。

## 構成

```mermaid
flowchart LR
  A[自分の端末] -->|Tailscale / DNS 53| G[AdGuard Home]
  A -->|Tailscale / HTTPS 8443| T[tailscale serve]
  subgraph M[ミニ PC]
    T -->|127.0.0.1:8223| G
    G --- D[(永続ボリューム)]
  end
  G -->|DNS over HTTPS| U[上流の DNS]
```

- DNS は NetworkPolicy で Tailscale からだけ受ける。家の LAN からは使えない。
- **`tailscale funnel` は使わない。** 管理画面がインターネットに公開される。
- ミニ PC 自身は AdGuard Home を使わない。使うと、AdGuard Home が止まったときにイメージを取得できず、復旧できなくなる。
- 上流の DNS、ブロックリスト、管理画面のパスワードは、管理画面で設定する。永続ボリュームに置き、Git には入れない。バックアップは取らない。
- 上流の DNS には `https://` で始まるもの（DNS over HTTPS）を使う。外への通信は443と53だけを許可している。
- 動画の広告など、本編と同じドメインから配信されるものは止められない。

## 端末でネットが使えないとき

ミニ PC か AdGuard Home が止まると、Tailscale をオンにした端末は名前解決ができなくなる。

1. 端末の Tailscale をオフにする。これで元の DNS に戻る。
2. 長引くなら、Tailscale の[管理画面](https://login.tailscale.com/admin/dns)で Override DNS servers をオフにする。
3. `kubectl -n adguard get pod` と `kubectl -n adguard logs deploy/adguard` で原因を見る。

## サイトが正しく表示されないとき

管理画面のクエリログで、止められたドメインを探して許可する。

## 更新する

`apps/adguard/adguard.yaml` のイメージのタグを変えてマージする。入れ替わる間は名前解決が止まる。

## 設定し直す

ミニ PC を作り直したときや、永続ボリュームを消したときに行う。

1. ミニ PC で、DNS と `tailscale serve` を設定する。

   ```sh
   sudo tailscale set --accept-dns=false --snat-subnet-routes=false
   sudo tailscale serve --bg --https=8443 http://127.0.0.1:8223
   ```

   `--snat-subnet-routes=false` は、AdGuard Home に端末ごとの IP アドレスを見せるため。
2. CoreDNS に、ミニ PC の新しい DNS の設定を読ませる。

   ```sh
   kubectl -n kube-system rollout restart deploy/coredns
   ```

3. 管理画面を開き、初期設定をする。管理画面のポートは `3000`、DNS のポートは `53` にする。
4. 答えが返ることを確かめる。広告のドメインは `0.0.0.0` になる。

   ```sh
   dig +short @$(tailscale ip -4 homelab) example.com
   dig +short @$(tailscale ip -4 homelab) doubleclick.net
   ```

5. Tailscale の[管理画面](https://login.tailscale.com/admin/dns)で、Global nameservers にミニ PC の Tailscale の IP アドレスだけを登録し、Override DNS servers をオンにする。ほかの DNS を並べると、そちらにも問い合わせが流れる。
