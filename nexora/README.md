# NEXORA Panel

Simple Hosting. Serious Isolation. Total Control.

Fork of HestiaCP (GPL-3.0, see ../LICENSE). Original copyright notices retained.

## Done (Phase 2/3 start)

- `web/css/src/themes/nexora-oled.css`: OLED theme (#000/#050505/#0A0A0A/#202020), default for new installs.
- `nexora/scripts/`: install, system-check, docker-check (real test container), update, repair, backup, restore, uninstall.
  Installer wraps the HestiaCP core installer; Classic mode = HestiaCP stack (nginx, php-fpm pools, per-user Linux accounts).

## Done (Phase 4/5/8/9 parts)

- `bin/v-nexora-site`: per-website runtime. Docker mode = own container + own bridge network (ICC off),
  non-root, cap-drop ALL, no-new-privileges, read-only rootfs, CPU/RAM/PID limits, port on 127.0.0.1 only.
  Classic mode = Hestia php-fpm pool / hardened systemd unit (Node/Python). Types: php, wordpress, node, python, static, proxy.
  IP must be configured on the host. Optional DNS zone, mail domain, Let's Encrypt.
- Web UI: `/list/site/` (Websites, start/stop/restart/rebuild/delete/logs, live CPU/RAM), `/add/site/` (Create Website wizard).
- `bin/v-nexora-dns-block` + `/list/dns-block/`: blocking (NXDOMAIN/0.0.0.0/sinkhole, IPv4/6, wildcard),
  DNS overrides (A/AAAA/CNAME/TTL), URL blocklists (https + public hosts only, SSRF-protected), resolver ACL (Unbound).
- API secrets stored as SHA-256 hash, shown once; expiry, disable flag, last-used tracking.
- Branding: APP_NAME = "NEXORA Panel" in footer, 2FA issuer, server pages (GPL notice kept).

## Done (rest)

- Docker Management (`/list/docker/`): containers, images (delete/prune), networks, live resource usage.
- Branding (`/edit/branding/`): name, title, footer, description, login text, mail sender, accent color,
  support/docs URL, logo/login logo/favicon upload (PNG/JPEG/WEBP only, 1 MB). License notice stays.
- Mailcow (`/list/mailcow/`, "OPSEC"): install central instance, connect API, domains/mailboxes/aliases/passwords.
  Disabled in Classic mode. Exim/Dovecot/Roundcube = "Kein OPSEC" (HestiaCP mail).
- Roles (`/list/roles/`) Super Admin/Admin/Reseller/User; resellers manage own customers (`/list/customers/`),
  ownership + allowed packages checked server side.
- Mode migration: `v-nexora-site migrate`, `nexora/scripts/migrate-mode.sh` (data never deleted, rollback per site).
- API docs (`/list/api-docs/`) with cURL/Python/PHP/JS; API permission groups `nexora-websites`, `nexora-admin`.
- `nexora/scripts/sync-core.sh`: applies NEXORA core over the HestiaCP base (hestia package held; update.sh re-syncs).
- Tests: `sudo nexora/tests/run.sh` (syntax, security patterns, DNS-block sandbox) + GitHub Actions.

## Update 3

- DNS blocking via Unbound RPZ with scope: domain only / subdomains only / domain + subdomains (verified with a real Unbound).
- Resellers: "log in as" customer and back, own API keys (group `nexora-reseller`), customer websites via API.
- API keys: expiry date, disable/enable, last used (UI + `v-nexora-access-key`). Role changes moved to admin-only `v-nexora-set-role`.
- API docs: quick start, key model, reseller integration flow with Python/PHP/Node, security checklist.

## Update 4

- Setup asks whether to install Docker (more security). It installs the current Docker Engine with Compose from Docker's
  own repository (`docker.io` of the distribution as fallback), because Mailcow needs Docker 24 or newer.
- Setup asks for the admin name and password. The password is set over stdin after the core installation, so it never
  appears in the process list, a log or a file.
- `migrate-mode.sh docker` offers to install Docker if it is missing.
- Fixed: the panel could not read the mode and always showed "Docker is not available on this system".
- Resellers can no longer create customers with names like `admin` or `docker`, whose groups have extra rights.
- Tests for the whole setup: `sudo nexora/tests/setup.sh` (also part of `run.sh`).

## Update 5

- Based on HestiaCP 1.10.11. `sync-core.sh` merges newer HestiaCP versions instead of replacing them with older files.
- `update.sh` updates HestiaCP and NEXORA together and repairs accounts, databases and mail domains that were created
  while the files of HestiaCP 1.10.9 were active on a newer HestiaCP.
- Installation test on fresh systems: `nexora/tests/e2e.sh`, `.github/workflows/nexora-install.yml`.
- Fixed with its help: PHP and static websites answered 403, reverse proxy websites could not be created, Node.js/Python
  in Classic mode gave up before the files were uploaded, containers had no access to databases (WordPress did not work),
  containers of deleted websites and customers kept running.
- Core files always belong to root, even if NEXORA was downloaded by another user.

## Known limits

- PHP in containers has no `mail()`, use SMTP (for example a mailbox of this server).
- Containers of PHP websites always use `public_html` as document root.
