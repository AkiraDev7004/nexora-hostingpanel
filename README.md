<h1 align="center">NEXORA Panel</h1>

<p align="center"><strong>Simple Hosting. Serious Isolation. Total Control.</strong></p>

<p align="center">
Self-hosted hosting control panel: CloudPanel-style website creation, one Docker container per website,
own DNS servers with domain blocking, Mailcow or Exim/Dovecot mail, resellers and a full API.
</p>

<p align="center">
	<a href="#installation">Installation</a> ·
	<a href="#features">Features</a> ·
	<a href="#screenshots">Screenshots</a> ·
	<a href="#api">API</a> ·
	<a href="#security">Security</a> ·
	<a href="#status">Project status</a>
</p>

![Websites](nexora/docs/screenshots/websites.png)

> **Screenshots:** rendered from the panel's real page templates and the NEXORA OLED theme, filled with sample data
> (example domains and documentation IP ranges). They are not mockups, but they were not taken on a live server either.

## Installation

Supported: **Debian 12, 13** and **Ubuntu 22.04, 24.04** (x86_64 / arm64), fresh server, root access.

```bash
git clone -b nexora https://github.com/AkiraDev7004/nexora-hostingpanel.git
```

```bash
sudo bash nexora-hostingpanel/nexora/scripts/install.sh
```

The interactive installer:

1. Detects OS, kernel, CPU, RAM, disk, IPs and virtualization (KVM, VMware, Proxmox VM, Proxmox LXC, bare metal).
2. Offers Complete / Minimal / Custom installation, Update, Repair, Uninstall.
3. **Asks whether you want Docker** (more security, recommended). If yes, it installs the current Docker Engine and tests it
   for real by starting and removing a locked-down test container: **Full Docker Mode**. If you say no, or Docker does not
   work on the system (for example in some Proxmox LXC containers), NEXORA uses **Classic Hosting Mode**.
4. **Asks for the admin name and password** (hidden input), the panel hostname and the admin e-mail.
5. Shows a summary, asks for confirmation, installs, and prints panel URL and status.

Your admin password is never written to a file or log. Leave it empty and NEXORA generates a strong one and saves it in
`/root/.nexora-admin`, which only root can read.

Other scripts in `nexora/scripts/`: `update.sh`, `repair.sh`, `backup.sh`, `restore.sh`, `uninstall.sh` (keeps website data),
`system-check.sh`, `docker-check.sh`, `migrate-mode.sh`.

## Features

### Create Website wizard (CloudPanel-style)

![Create Website](nexora/docs/screenshots/create-website.png)

- Types: **PHP, WordPress, Node.js, Python, Static, Reverse Proxy**. Only the fields the type needs are shown.
- Choose domain, **IP address** (IPv4/IPv6, must really be configured on the server), runtime version, CPU/RAM limits,
  Let's Encrypt, mail domain and DNS zone.
- One click: web domain, container or service, Nginx reverse-proxy config, SSL, DNS and mail are set up automatically.
- WordPress is downloaded and connected to its own database, only the site title and the WordPress login are left to choose.
- Databases also work from the containers: `localhost` in PHP, the socket `/run/mysqld/mysqld.sock` in Node.js and Python.
- Reverse proxy websites can only be created by administrators, because they could reach internal services of the server.

### One Docker container per website

![Docker](nexora/docs/screenshots/docker.png)

Every website (not every user) gets its own container and its own network:

| Protection                 | How                                                      |
| -------------------------- | -------------------------------------------------------- |
| No root                    | runs as the site owner's UID                             |
| No capabilities            | `--cap-drop ALL`, `no-new-privileges`                    |
| Read-only root filesystem  | `--read-only`, small `tmpfs` for `/tmp`                  |
| Isolated network           | own bridge network per site, inter-container traffic off |
| Not reachable from outside | port bound to `127.0.0.1`, only Nginx talks to it        |
| Limits                     | CPU, RAM (no swap), max. 256 processes, log rotation     |
| No Docker socket           | never mounted                                            |

Docker Management: containers, images (delete / prune), networks, live resource usage.
Per website: start, stop, restart, rebuild, change limits, logs.

![Docker resource usage](nexora/docs/screenshots/docker-usage.png)

### Classic Hosting Mode

For systems without working Docker (e.g. Proxmox LXC), or if you say no to Docker in the setup. Each account has its own Linux user, each site its own
PHP-FPM pool, and Node.js/Python run as hardened systemd services (`ProtectSystem=strict`, no capabilities, memory and CPU limits).
The panel shows clearly: _"Docker is not available on this system. NEXORA is running in Classic Hosting Mode."_
Classic Mode is not presented as equally isolated as Docker.

**Switching modes:** `migrate-mode.sh` moves every site between Classic and Docker. Website data is never deleted;
a site that fails to migrate keeps running on its old runtime.

### DNS: own nameservers, blocking, redirects

![DNS Blocking](nexora/docs/screenshots/dns-blocking.png)

- Authoritative zones and records (A, AAAA, CNAME, MX, TXT, NS, SRV, CAA, PTR, SOA), DNSSEC (HestiaCP base).
- Separate recursive **resolver** (Unbound) with access control, so the public nameserver never becomes an open resolver.
- **Domain blocking** with scope:
  - _only the domain_ (`example.com` blocked, `www.example.com` works)
  - _only subdomains_ (`*.example.com`, the domain itself still works)
  - _domain + all subdomains_
- Block answers: NXDOMAIN, `0.0.0.0` / `::`, or your own sinkhole IPv4/IPv6.
- **DNS redirects** (A, AAAA, CNAME, TTL) with the same scopes.
- **Blocklists** from URLs (hosts files or domain lists), deduplicated, enable/disable/update.
  Only `https://` URLs to public hosts are accepted (SSRF protection).
- HTTP redirects (301/302) are separate and run through Nginx.

### Mail: Mailcow ("OPSEC") or Exim/Dovecot/Roundcube ("Kein OPSEC")

![Mailcow](nexora/docs/screenshots/mailcow.png)

- **Mailcow:** one central instance (not one per website), installed from the panel, managed via its API:
  domains, mailboxes, quotas, passwords, aliases. Spam filter, DKIM, SPF, DMARC, TLS included. Needs Docker.
- **Exim + Dovecot + Roundcube:** works in both modes. Roundcube is the webmail; Exim/Dovecot are the server.
- Neither option guarantees anonymity.

### Resellers and roles

![Reseller customers](nexora/docs/screenshots/reseller-customers.png)

- Roles: Super Admin, Admin, Reseller, User. Only admins can change roles.
- Resellers create, suspend and delete **their own** customers, may only assign packages the admin allowed,
  and can **log in as** a customer and back. Ownership is checked on the server for every action.

![Roles](nexora/docs/screenshots/roles.png)

### White label

![Branding](nexora/docs/screenshots/branding.png)

Product name, browser title, footer, description, login text, mail sender name, accent color, support and docs URL,
logo, login logo and favicon (PNG/JPEG/WEBP). License notices stay, as GPL-3.0 requires.

### OLED dark mode

True black (`#000000`) background, `#0A0A0A` cards, `#202020` borders, white text. No gradients, no glass effects.
Light mode stays available.

### Also included from the HestiaCP base

Nginx + PHP-FPM with multiple PHP versions, MariaDB/MySQL/PostgreSQL with phpMyAdmin, Let's Encrypt with auto renewal,
file manager, cron jobs, SSH/SFTP users and keys, backups (local, FTP, SFTP, B2, rclone), firewall + fail2ban,
two-factor login (TOTP), server monitoring with charts, IPv4/IPv6 management.

## API

![API docs](nexora/docs/screenshots/api-docs.png)

- Closed by default: the administrator first adds the IP addresses that may use the API under
  Server settings → Security → System → Allowed IP addresses for API.
- Create keys under **API Keys**. Users and resellers can create their own.
- The secret is shown **once** and stored only as a SHA-256 hash. Keys created before NEXORA are hashed automatically
  on install/update (`v-nexora-migrate-keys`); existing integrations keep working.
- Expiry date, disable/enable, "last used".
- A non-admin key can only act on its own account. Permission groups: `nexora-websites`, `nexora-reseller`, `nexora-admin`.
- The built-in **API Documentation** page explains everything step by step: quick start, request fields, all endpoints,
  error codes, and a full reseller flow (order paid → create customer → create WordPress site) in cURL, Python, PHP and Node.js.

```bash
curl -s https://panel.example.com:8083/api/ \
	-d access_key=KEY -d secret_key=SECRET \
	-d cmd=v-nexora-site -d arg1=list -d arg2=alice -d arg3=json
```

## Security

- Every panel action that changes something needs a CSRF token; every permission check runs on the server.
- No user input reaches a shell unescaped; all NEXORA commands validate their arguments.
- Containers: see the table above. Resolver only answers allowed networks. Mail is not an open relay (Exim/Mailcow defaults).
- Admin actions are logged.
- Tests: `sudo nexora/tests/run.sh` (syntax, security patterns, DNS blocking with real Unbound, API key migration, setup
  questions), also run by GitHub Actions on every push.
- Installation test: GitHub Actions installs NEXORA on fresh Debian and Ubuntu systems, every week and on every change of
  `main`, and uses it: login, all website types, databases, mail, DNS, API, resellers and an update (`nexora/tests/e2e.sh`).

## Status

NEXORA is new. The complete installation is tested automatically (see above), but only in fresh test systems, not with
real customers. Let's Encrypt and Mailcow need public servers and are not part of these tests. Please try it on a fresh VM first and
report issues.

How it is built: NEXORA is a fork of [HestiaCP](https://github.com/hestiacp/hestiacp), currently based on version 1.10.11.
The installer installs the newest HestiaCP and then applies the NEXORA core on top (`sync-core.sh`). If HestiaCP is newer
than the version NEXORA is based on, both are merged, so no security fix gets lost.

**Updates:** run this regularly. It updates NEXORA and HestiaCP together, because apt alone must not replace the NEXORA
files (the `hestia` package is held).

```bash
cd nexora-hostingpanel && sudo bash nexora/scripts/update.sh
```

Feature overview of the NEXORA parts: [`nexora/README.md`](nexora/README.md).

![Website](nexora/docs/screenshots/website.png)

## License

GPL-3.0, see [LICENSE](LICENSE). NEXORA Panel is based on HestiaCP (© HestiaCP contributors), which is based on VestaCP.
All original copyright and license notices are kept.
