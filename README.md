# vps-qfeeds

Minimal static package feed and POSIX `/bin/sh` installer/updater for Linux VPS (`x86_64` & `aarch64`), hosted on Cloudflare Pages (`https://vps.oooe.top/`).

## Layout

Fixed directory layout on target VPS:
- `/root/subapp/usr/sbin/` — executables (atomically replaced via `mv -f` on upgrade)
- `/root/subapp/etc/` — configs (never overwritten if already present)
- `/etc/systemd/system/` — systemd units (never overwritten if already present)
- `/root/subapp/.installed/` — installed package sha256 markers

## Packages

- `quictun_server` — `q741451/quictun` (`quictun_server@.service` + `EnvironmentFile`)
- `ss_server` — `q741451/shadowsocks-libev` (`ss_server@.service` + JSON config)
- `kcptun_server` — `nebulabox/kcptun` (`kcptun_server@.service` + JSON config)
- `hev_socks5_server` — `heiher/hev-socks5-server` (`hev_socks5_server@.service` + YAML config)
- `intraportmap` — `q741451/intraportmap` (`intraportmap@.service` + `EnvironmentFile`, supports unlimited `@<name>` instances)
- `portfwd` — `iptables`/`ip6tables` multi-port `REDIRECT` manager via dedicated `SUBAPP_PORTFWD` chain (`portfwd.service`)

## Quick One-Liners

```sh
# Install all packages (preset ALL)
curl -fsSL https://vps.oooe.top/install.sh | sh -s -- -p ALL

# Install from custom config file or URL
curl -fsSL https://vps.oooe.top/install.sh | sh -s -- -c /path/to/my.conf

# Upgrade only already-installed packages (sha256 verified, atomic replace, configs untouched)
curl -fsSL https://vps.oooe.top/install.sh | sh -s -- --upgrade
```

## Cloudflare Pages Setup

1. Create a Cloudflare Pages project named `vps-qfeeds` and bind custom domain `vps.oooe.top` (DNS CNAME `vps.oooe.top` -> `vps-qfeeds.pages.dev`).
2. In GitHub repo Settings → Secrets and variables → Actions:
   - Secrets: `CLOUDFLARE_API_TOKEN`, `CLOUDFLARE_ACCOUNT_ID`
   - Variable: `FEED_BASE_URL` = `https://vps.oooe.top`
