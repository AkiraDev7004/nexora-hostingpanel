#!/usr/bin/env bash
# NEXORA Installation Wizard (GPL-3.0). Wraps the HestiaCP installer core.
D="$(dirname "$(readlink -f "$0")")"
ROOT="$(readlink -f "$D/../..")"
. "$D/lib.sh"
need_root
clear 2> /dev/null
logo
printf "${CB}NEXORA Installation Wizard${C0}\n\n"
eval "$("$D/system-check.sh" --env)"
"$D/system-check.sh"
[ "$SUPPORTED" = yes ] || {
	err "Aborting: unsupported OS"
	exit 1
}

printf "\n${CB}Installation type${C0}\n  [1] Complete Installation\n  [2] Minimal Installation\n  [3] Custom Installation\n  [4] Update Existing Installation\n  [5] Repair Installation\n  [6] Uninstall NEXORA\n"
while :; do
	ask "Select [1-6]: "
	sel="$REPLY"
	[[ "$sel" =~ ^[1-6]$ ]] && break
	err "Please enter a number from 1 to 6."
done
case "$sel" in 4) exec "$D/update.sh" ;; 5) exec "$D/repair.sh" ;; 6) exec "$D/uninstall.sh" ;; esac
# The core refuses to install over an existing panel, so say it before all the questions
if [ -d /usr/local/hestia ]; then
	err "A panel is already installed on this server (/usr/local/hestia)."
	echo "  Start again and choose [4] Update or [5] Repair, or use a fresh server for a new installation."
	exit 1
fi
# HestiaCP is always installed in its newest version. Make sure that NEXORA fits to it before
# anything is installed.
url=https://raw.githubusercontent.com/hestiacp/hestiacp/release/src/deb/hestia/control
latest="$({ curl -fsSL -m 20 "$url" || wget -q -T 20 -O - "$url"; } 2> /dev/null | sed -n 's/^Version: *//p')"
if [ -n "$latest" ] && ! core_prepare "$ROOT" "$latest"; then
	core_cleanup "$ROOT"
	err "This NEXORA version does not fit to the current HestiaCP $latest yet. Nothing was installed."
	echo "  Get the newest NEXORA version with 'git pull' and start again. Details: $NX_LOG"
	exit 1
fi
core_cleanup "$ROOT"

# --- Docker: yes or no ---
DOCKER=no
MODE=classic
DOCKER_INFO="No (your choice)"
printf "\n${CB}Docker${C0}\n"
echo "  With Docker your server is more secure: every website runs in its own locked"
echo "  container with its own files and network, without root rights and with CPU/RAM"
echo "  limits. A hacked website is much less likely to reach your other websites."
echo "  Without Docker, all websites of an account share one Linux user, and Mailcow is"
echo "  not available (Classic Hosting Mode)."
[[ "$VIRT" == lxc* ]] && warn "This is an LXC container. Docker often does not work here, so it is tested first."
had_docker=no
question="Install Docker? (more security, recommended)"
if command -v docker > /dev/null; then
	had_docker=yes
	question="Docker is already installed. Use it for your websites? (more security, recommended)"
fi
if ask_yn "$question" y; then
	if setup_docker; then
		DOCKER=yes
		MODE=docker
		DOCKER_INFO="Yes, one container per website"
	else
		DOCKER_INFO="No (does not work on this system)"
		# Do not leave an unused root service behind
		[ $had_docker = no ] && systemctl disable --now docker docker.socket containerd >> "$NX_LOG" 2>&1
		warn "Docker is not available on this system. NEXORA will run in Classic Hosting Mode."
		[[ "$PROXMOX" == lxc* ]] && warn "For the best Docker compatibility, we recommend running NEXORA inside a dedicated Proxmox VM."
	fi
else
	warn "NEXORA will run in Classic Hosting Mode, with less isolation between websites."
	echo "  You can add Docker later: /usr/local/nexora/scripts/migrate-mode.sh docker"
fi

declare -A C=([core]=yes [nginx]=yes [php]=yes [mariadb]=yes [postgresql]=no [dns]=yes [mail]=yes [roundcube]=yes [mailcow]=no [letsencrypt]=yes [firewall]=yes [node]=yes [python]=yes)
[ "$sel" = 2 ] && C+=([dns]=no [mail]=no [roundcube]=no [node]=no [python]=no)
if [ "$sel" = 3 ]; then
	printf "\n${CB}Components${C0}\n"
	for k in nginx php node python mariadb postgresql dns mail roundcube mailcow letsencrypt firewall; do
		if [ $k = mailcow ] && [ $DOCKER = no ]; then
			printf "  ${CD}%-12s not available (requires Docker)${C0}\n" $k
			continue
		fi
		read -rp "  $(printf '%-12s' $k) [${C[$k]}] (y/n): " a
		[[ "$a" =~ ^[yY] ]] && C[$k]=yes
		[[ "$a" =~ ^[nN] ]] && C[$k]=no
	done
fi
[ $DOCKER = no ] && C[mailcow]=no
[ "${C[mailcow]}" = yes ] && C[mail]=no

printf "\n${CB}Server${C0}\n"
DEF_HOST="$(hostname -f 2> /dev/null)"
DEF_HOST="${DEF_HOST,,}"
valid_hostname "$DEF_HOST" || DEF_HOST=""
while :; do
	ask "Panel hostname, full domain e.g. panel.example.com${DEF_HOST:+ [$DEF_HOST]}: " "$DEF_HOST"
	HOST="${REPLY,,}"
	valid_hostname "$HOST" && break
	err "Not a full domain name. It needs at least two dots, e.g. panel.example.com. Try again."
done

# --- Admin account: name and password ---
printf "\n${CB}Admin account${C0}\n"
while :; do
	ask "Admin name for the login [nexadmin]: " nexadmin
	ADMIN="${REPLY,,}"
	valid_admin_name "$ADMIN" && break
done
echo "  Password: at least 8 characters with upper and lower case letters and a number."
echo "  Nothing is shown while you type. Leave it empty to get a strong random password."
while :; do
	ask_hidden "Admin password: "
	ADMIN_PASS="$REPLY"
	[ -z "$ADMIN_PASS" ] && break
	valid_admin_password "$ADMIN_PASS" || continue
	ask_hidden "Repeat the password: "
	[ "$REPLY" = "$ADMIN_PASS" ] && break
	err "The passwords are not the same. Try again."
done
REPLY=""
while :; do
	ask "Admin e-mail: "
	EMAIL="$REPLY"
	valid_email "$EMAIL" && break
	err "Not a valid e-mail address, e.g. admin@example.com. Try again."
done

printf "\n${CB}NEXORA Installation Summary${C0}\n"
info "Operating System" "$OS_NAME"
info "Virtualization" "$VTYPE"
info "Docker" "$DOCKER_INFO"
info "Installation Mode" "$([ $MODE = docker ] && echo 'Full Docker Mode' || echo 'Classic Hosting Mode')"
info "Panel hostname" "$HOST"
info "Admin name" "$ADMIN"
info "Admin password" "$([ -n "$ADMIN_PASS" ] && echo 'chosen by you' || echo 'random, will be generated')"
info "Admin e-mail" "$EMAIL"
echo "  Components:"
for k in "${!C[@]}"; do [ "${C[$k]}" = yes ] && echo "    * $k"; done
ask_yn "Proceed?" n || exit 0
yn() { [ "${C[$1]}" = yes ] && echo yes || echo no; }
installer="$ROOT/install/hst-install.sh"
# The core only gets a random password: its command line is visible to every process on
# the server while it runs. The chosen password is set afterwards.
CORE_PASS="$(head -c 24 /dev/urandom | base64 | tr -dc A-Za-z0-9)"
step 1 4 "Installing hosting core (nginx/php-fpm/db/dns/mail)"
bash "$installer" --interactive no --force --hostname "$HOST" --email "$EMAIL" --username "$ADMIN" --password "$CORE_PASS" \
	--apache no --phpfpm "$(yn php)" --multiphp "$(yn php)" --mysql "$(yn mariadb)" --postgresql "$(yn postgresql)" \
	--named "$(yn dns)" --exim "$(yn mail)" --dovecot "$(yn mail)" --clamav no --spamassassin no \
	--iptables "$(yn firewall)" --fail2ban "$(yn firewall)" --api yes >> "$NX_LOG" 2>&1 || {
	err "Core install failed. Last log lines:"
	tail -n 25 "$NX_LOG" | sed 's/^/    /'
	echo "  Full log: $NX_LOG - fix the cause and run install.sh again."
	exit 1
}
ok "Core installed"
# Right after the core, so the login works even if a later step fails
CRED=/root/.nexora-admin
rm -f "$CRED"
if [ -n "$ADMIN_PASS" ] && printf '%s\n' "$ADMIN_PASS" | /usr/local/hestia/bin/v-change-user-password "$ADMIN" >> "$NX_LOG" 2>&1; then
	PASS_INFO="the one you chose"
	ok "Admin account '$ADMIN' created with your password"
else
	[ -n "$ADMIN_PASS" ] && warn "Your password could not be set (see $NX_LOG), a random one is used."
	(
		umask 077
		printf 'user=%s\npassword=%s\n' "$ADMIN" "$CORE_PASS" > "$CRED"
	)
	PASS_INFO="random, saved in $CRED (only root can read it)"
	ok "Admin account '$ADMIN' created"
fi
unset ADMIN_PASS CORE_PASS
step 2 4 "Applying NEXORA configuration"
install -d -m 750 /usr/local/nexora
install -d -m 755 /etc/nexora
cp -r "$ROOT/nexora/." /usr/local/nexora/
printf 'MODE=%s\nDOCKER=%s\nNODE=%s\nPYTHON=%s\nMAILCOW=%s\n' $MODE $DOCKER "$(yn node)" "$(yn python)" "$(yn mailcow)" > /etc/nexora/nexora.conf
"$D/sync-core.sh" || {
	err "Applying NEXORA files failed"
	exit 1
}
# API for all users; every key stays scoped to its owner by the API user-argument check
/usr/local/hestia/bin/v-change-sys-config-value API_SYSTEM 2
/usr/local/hestia/bin/v-change-sys-config-value THEME nexora-oled
/usr/local/hestia/bin/v-change-sys-config-value APP_NAME "NEXORA Panel"
step 3 4 "Runtimes"
[ "$(yn node)" = yes ] && apt-get -y -qq install nodejs npm >> "$NX_LOG" 2>&1 && ok "Node.js"
apt-get -y -qq install unbound >> "$NX_LOG" 2>&1 && mkdir -p /etc/unbound/unbound.conf.d && printf "server:\n  interface: 127.0.0.1@5335\n  access-control: 127.0.0.0/8 allow\n" > /etc/unbound/unbound.conf.d/nexora.conf && systemctl restart unbound >> "$NX_LOG" 2>&1 && ok "Unbound resolver (127.0.0.1:5335, local only)"
[ "$(yn python)" = yes ] && apt-get -y -qq install python3 python3-venv >> "$NX_LOG" 2>&1 && ok "Python"
if [ "$(yn mailcow)" = yes ]; then git clone -q https://github.com/mailcow/mailcow-dockerized /opt/mailcow-dockerized >> "$NX_LOG" 2>&1 && ok "Mailcow fetched to /opt/mailcow-dockerized (run generate_config.sh)"; fi
step 4 4 "Final verification"
for s in nginx hestia; do systemctl is-active -q $s && ok "$s active" || err "$s inactive"; done
IP="$(echo $IPS | awk '{print $1}')"
printf "\n${CG}${CB}NEXORA PANEL INSTALLED SUCCESSFULLY${C0}\n"
info "Panel URL" "https://${IP}:8083"
info "Installation Mode" "$MODE"
info "Docker" "$DOCKER_INFO"
info "Admin name" "$ADMIN"
info "Admin password" "$PASS_INFO"
info "Change password" "/usr/local/hestia/bin/v-change-user-password $ADMIN"
echo
echo "  Restart the server once to finish the installation: reboot"
