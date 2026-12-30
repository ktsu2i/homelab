# homelab

English | [日本語](README.ja.md)

Configuration for a k3s cluster on a mini PC at home. It hosts my blog, [ktsu2i.dev](https://ktsu2i.dev), and private Vaultwarden and AdGuard Home instances.

![Overview: the blog is served through Cloudflare Tunnel, Vaultwarden and AdGuard Home are reached over Tailscale, Flux deploys from GitHub, and Alloy sends metrics and logs to Grafana Cloud](docs/assets/overview.svg)

No ports are open on the home router. See [the architecture document](docs/design/architecture.md) (in Japanese) for details.

## Hardware

One mini PC runs everything.

| Item | Spec |
| --- | --- |
| Model | HP EliteDesk 800 G6 DM (used) |
| CPU | Core i3-10100T (4 cores, 8 threads) |
| RAM | DDR4 16 GB |
| Storage | M.2 SSD 256 GB |
| Network | Wired LAN |
| OS | Debian 13 |

## What's running

| App | Role | Access |
| --- | --- | --- |
| [Blog](https://github.com/ktsu2i/blog) (production) | Static Astro site served by nginx at [ktsu2i.dev](https://ktsu2i.dev) | Public |
| [Blog](https://github.com/ktsu2i/blog) (staging) | Checks before a production release | Only me (Cloudflare Access) |
| [Vaultwarden](https://github.com/dani-garcia/vaultwarden) | Password manager, backed up daily to Cloudflare R2 | Only me (Tailscale) |
| [AdGuard Home](https://github.com/AdguardTeam/AdGuardHome) | Blocks ads and trackers through DNS | Only me (Tailscale) |
| [cloudflared](https://github.com/cloudflare/cloudflared) | Exposes the blog through Cloudflare Tunnel | - |
| [Grafana Alloy](https://github.com/grafana/alloy) | Sends metrics, logs and Kubernetes events to Grafana Cloud | - |
| [Flux](https://github.com/fluxcd/flux2) | Applies this repository to the cluster | - |

## Tools and services

| Area | Used |
| --- | --- |
| Kubernetes | [k3s](https://k3s.io) |
| Public access | Cloudflare Tunnel |
| Private access | Tailscale |
| Deployment | Flux, GHCR |
| Configuration outside the cluster | Terraform, GitHub Actions |
| Secrets | SOPS + age |
| Backups | restic, Cloudflare R2 |
| Uptime monitoring | Grafana Cloud Synthetic Monitoring |
| Metrics and logs | Grafana Alloy, Grafana Cloud |

## Documentation

The documents below are written in Japanese.

| Purpose | Location | Contents |
| --- | --- | --- |
| Design | [docs/design](docs/design) | [Architecture and future work](docs/design/architecture.md), [blog](docs/design/blog.md) |
| Operations | [docs/guide](docs/guide) | [Day-to-day operations and troubleshooting](docs/guide/operations.md), [running Vaultwarden](docs/guide/vaultwarden.md), [running AdGuard Home](docs/guide/adguard.md) |
| Study | [docs/study](docs/study/README.md) | A course for learning Kubernetes from scratch (10 units) |
