#!/usr/bin/env bash
# NEXORA Panel - shared shell library (GPL-3.0, derived from HestiaCP)
set -o pipefail
C0=$'\e[0m'
CB=$'\e[1m'
CR=$'\e[31m'
CG=$'\e[32m'
CY=$'\e[33m'
CC=$'\e[36m'
CD=$'\e[90m'
NX_LOG="${NX_LOG:-/var/log/nexora/install.log}"
mkdir -p "$(dirname "$NX_LOG")" 2> /dev/null && touch "$NX_LOG" && chmod 600 "$NX_LOG"
log() { echo "[$(date -Is)] $*" >> "$NX_LOG"; }
ok() {
	printf "  ${CG}[ OK ]${C0} %s\n" "$*"
	log "OK $*"
}
warn() {
	printf "  ${CY}[WARN]${C0} %s\n" "$*"
	log "WARN $*"
}
err() {
	printf "  ${CR}[FAIL]${C0} %s\n" "$*"
	log "FAIL $*"
}
info() {
	printf "  ${CD}%-22s${C0} %s\n" "$1" "$2"
	log "INFO $1 $2"
}
logo() {
	printf "${CB}${CC}"
	cat << 'L'
  _   _ _______  _____  ____      _
 | \ | | ____\ \/ / _ \|  _ \    / \
 |  \| |  _|  \  / | | | |_) |  / _ \
 | |\  | |___ /  \ |_| |  _ <  / ___ \
 |_| \_|_____/_/\_\___/|_| \_\/_/   \_\
L
	printf "${C0}${CB}  NEXORA PANEL${C0}\n  ${CD}Simple Hosting. Serious Isolation. Total Control.${C0}\n\n"
}
need_root() { [ "$(id -u)" -eq 0 ] || {
	err "Root privileges required"
	exit 1
}; }
step() {
	printf "\n${CB}[%s/%s]${C0} %s\n" "$1" "$2" "$3"
	log "STEP $1/$2 $3"
}

# --- Questions ---
no_input() {
	printf '\n'
	err "No input. Please run this script in a terminal."
	exit 1
}
# Reads an answer into REPLY. $1 = question, $2 = default for an empty answer.
ask() {
	read -rp "  $1" REPLY || [ -n "$REPLY" ] || no_input
	REPLY="${REPLY:-${2:-}}"
}
# Same for passwords: nothing is shown on the screen.
ask_hidden() {
	IFS= read -rsp "  $1" REPLY || [ -n "$REPLY" ] || no_input
	printf '\n'
}
# Yes/no question. $1 = question, $2 = default (y or n). Status 0 = yes.
ask_yn() {
	local hint="y/N"
	[ "$2" = y ] && hint="Y/n"
	while :; do
		ask "$1 [$hint]: " "$2"
		case "${REPLY,,}" in
			y | yes | j | ja) return 0 ;;
			n | no | nein) return 1 ;;
		esac
		err "Please answer y or n."
	done
}

# --- Checks for the answers ---
# They are as strict as the HestiaCP core, which only complains after everything is
# installed (admin name) or stops the installation (host name, e-mail).
valid_hostname() { # needs at least three parts: panel.example.com
	[[ "$1" =~ ^([a-z0-9](-?[a-z0-9])*\.)+[a-z0-9](-?[a-z0-9])+\.[a-z]{2,63}$ ]] && [ "${#1}" -le 253 ]
}
valid_email() {
	[[ "$1" =~ ^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,63}$ ]]
}
valid_admin_name() {
	if ! [[ "$1" =~ ^[a-z][a-z0-9_-]{0,28}[a-z0-9]$ ]]; then
		err "Use 2 to 30 characters: a-z, 0-9, - and _. Start with a letter, end with a letter or number."
		return 1
	fi
	# Accounts the server packages create, and names HestiaCP refuses
	case "$1" in
		aria | aria_log | bind | clamav | ddl | ddl_recovery | debian-spamd | docker | dovecot | dovenull | ftp | \
			hestia* | ib | ib_buffer | mysql | mysql_upgrade | nginx | performance | phpmyadmin | postfix | postgres | \
			proftpd | redis | root | roundcube | sudo | unbound | vmail | vsftpd)
			err "The name '$1' is reserved for a system service. Choose another one."
			return 1
			;;
	esac
	if getent passwd "$1" > /dev/null || getent group "$1" > /dev/null; then
		err "The name '$1' is already used on this server. Choose another one."
		return 1
	fi
}
valid_admin_password() {
	local LC_ALL=C
	# Same rule as the password form in the panel
	if [ "${#1}" -lt 8 ] || ! [[ "$1" =~ [a-z] && "$1" =~ [A-Z] && "$1" =~ [0-9] ]]; then
		err "Too weak: at least 8 characters with an upper case letter, a lower case letter and a number."
		return 1
	fi
	# Other characters depend on the terminal settings and could lock the admin out.
	# HestiaCP reads passwords that start with /tmp/ as a file name.
	if ! [[ "$1" =~ ^[[:graph:]]([[:print:]]*[[:graph:]])?$ ]] || [[ "$1" == /tmp/* ]]; then
		err "Only use letters without accents, numbers and common special characters."
		return 1
	fi
}

# --- Docker ---
# Current Docker Engine with Compose from Docker's own repository. Mailcow needs
# Docker 24 and Compose v2, but Debian 12 for example only ships Docker 20.10.
install_docker_official() {
	local id codename added="" list=/etc/apt/sources.list.d/docker.list key=/etc/apt/keyrings/docker.asc
	id="$(. /etc/os-release && echo "$ID")"
	codename="$(. /etc/os-release && echo "$VERSION_CODENAME")"
	apt-get -y -qq -o DPkg::Lock::Timeout=300 install ca-certificates curl
	# Leave an existing Docker repository alone
	if ! grep -rqs "download.docker.com" /etc/apt/sources.list /etc/apt/sources.list.d; then
		install -d -m 755 /etc/apt/keyrings
		curl -fsSL --retry 2 "https://download.docker.com/linux/$id/gpg" -o "$key" || return 1
		chmod 644 "$key"
		echo "deb [arch=$(dpkg --print-architecture) signed-by=$key] https://download.docker.com/linux/$id $codename stable" > "$list"
		added=1
	fi
	# Second try: on a fresh server the automatic updates may still block apt
	apt-get -qq update || {
		sleep 15
		apt-get -qq update
	}
	apt-get -y -qq -o DPkg::Lock::Timeout=300 install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin && return 0
	[ -n "$added" ] && rm -f "$list" "$key"
	return 1
}
install_docker() {
	(
		export DEBIAN_FRONTEND=noninteractive
		apt-get -qq update
		install_docker_official || {
			log "WARN Docker repository failed, using the docker.io package of the distribution"
			apt-get -qq update
			apt-get -y -qq -o DPkg::Lock::Timeout=300 install docker.io
		}
	) >> "$NX_LOG" 2>&1
}
# Installs Docker if it is missing, starts it and runs the real container test.
setup_docker() {
	if ! command -v docker > /dev/null; then
		printf "  Installing Docker, this takes about a minute...\n"
		install_docker || err "Docker could not be installed (see $NX_LOG)"
	fi
	systemctl enable --now docker >> "$NX_LOG" 2>&1
	"$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/docker-check.sh"
}

# --- HestiaCP core ---
# NEXORA contains a changed copy of HestiaCP. Apt only offers the newest HestiaCP, which can be
# newer than the version this copy is based on.
CORE_REPO=https://github.com/hestiacp/hestiacp.git
CORE_TMP=""
core_base() { sed -n 's/^Version: *//p' "$1/src/deb/hestia/control"; }
core_version() { sed -E 's/-[0-9]+\+.*$//'; } # 1.10.11-1+debian12 -> 1.10.11
core_installed() { dpkg-query -W -f='${Version}' hestia 2> /dev/null | core_version; }
# NEXORA is installed, but from a time when it did not note the version of its core files.
# These versions replaced the files of HestiaCP 1.10.10 and newer with those of 1.10.9.
core_outdated() { [ -e /usr/local/hestia/bin/v-nexora-site ] && [ ! -e /etc/nexora/core-version ]; }
core_git() { git -c safe.directory='*' -c user.name=NEXORA -c user.email=nexora@localhost -c commit.gpgsign=false -C "$@"; }

# Prepares the NEXORA files for HestiaCP version $2 and puts their folder into CORE_SOURCE.
# $1 = NEXORA folder. If HestiaCP is newer than our copy, its changes are merged into a temporary
# folder. Our older files would otherwise replace the newer ones and undo security fixes.
core_prepare() {
	local root="$1" version="$2" base commit file
	base="$(core_base "$root")"
	CORE_SOURCE="$root"
	[ "$version" = "$base" ] && return 0
	dpkg --compare-versions "$version" gt "$base" || return 1
	CORE_TMP="$(mktemp -d)"
	CORE_SOURCE="$CORE_TMP/nexora"
	{
		[ "$(core_git "$root" rev-parse --is-shallow-repository)" = false ] || core_git "$root" fetch -q --unshallow origin
		core_git "$root" fetch -q --no-tags "$CORE_REPO" "refs/tags/$version" \
			&& commit="$(core_git "$root" rev-parse FETCH_HEAD)" \
			&& core_git "$root" worktree add -q --detach "$CORE_SOURCE" HEAD \
			&& core_git "$CORE_SOURCE" merge -q -X ours --no-edit "$commit"
	} >> "$NX_LOG" 2>&1 || return 1
	# The files changed by both sides must at least be valid
	while read -r file; do
		case "$file" in
			*.sh | bin/*) bash -n "$CORE_SOURCE/$file" ;;
			*.php) ! command -v php > /dev/null || php -l "$CORE_SOURCE/$file" > /dev/null ;;
		esac >> "$NX_LOG" 2>&1 || return 1
	done < <(core_git "$CORE_SOURCE" diff --name-only --diff-filter=M "$commit" HEAD -- bin func web)
}
core_cleanup() { # $1 = NEXORA folder
	[ -n "$CORE_TMP" ] || return 0
	core_git "$1" worktree remove --force "$CORE_TMP/nexora" 2> /dev/null
	rm -rf "$CORE_TMP"
	CORE_TMP=""
}
