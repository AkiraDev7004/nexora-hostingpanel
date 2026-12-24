#!/usr/bin/env bash
# Applies NEXORA's modified core (bin, func, web, templates, api groups) on top of the
# installed HestiaCP. The hestia package is held so that apt does not replace these files;
# update.sh updates both and runs this script again.
. "$(dirname "$(readlink -f "$0")")/lib.sh"
need_root
D="$(dirname "$(readlink -f "$0")")"
ROOT="$(readlink -f "$D/../..")"
H=/usr/local/hestia
[ -d "$H/bin" ] || {
	err "HestiaCP base not installed"
	exit 1
}
VERSION="$(core_installed)"
VERSION="${VERSION:-$(core_base "$ROOT")}"
trap 'core_cleanup "$ROOT"' EXIT
core_prepare "$ROOT" "$VERSION" || {
	err "This NEXORA version (for HestiaCP $(core_base "$ROOT")) does not fit to the installed HestiaCP $VERSION."
	echo "  Nothing was changed. Run update.sh to get the newest version of both. Details: $NX_LOG"
	exit 1
}
[ "$CORE_SOURCE" = "$ROOT" ] || ok "HestiaCP $VERSION is newer than this NEXORA version, its changes were merged"
core_outdated && CATCH_UP=yes || CATCH_UP=no

command -v rsync > /dev/null || apt-get -y -qq install rsync >> "$NX_LOG" 2>&1
# Always owned by root: the panel runs these files as root, no matter who downloaded NEXORA
copy() { rsync -a --chown=root:root --chmod=a+rX,go-w "$@"; }
copy "$CORE_SOURCE/bin/" "$H/bin/" && copy "$CORE_SOURCE/func/" "$H/func/" || exit 1
copy --exclude 'css/src' --exclude 'js/src' "$CORE_SOURCE/web/" "$H/web/" || exit 1
install -d "$H/data/api" && install -m 644 "$ROOT"/install/common/api/nexora-* "$H/data/api/"
install -d "$H/data/templates/web/nginx/php-fpm" && install -m 644 "$ROOT"/install/deb/templates/web/nginx/php-fpm/nexora-* "$H/data/templates/web/nginx/php-fpm/"
install -d -m 750 /usr/local/nexora && rsync -a --chown=root:root "$ROOT/nexora/" /usr/local/nexora/
# The panel runs as "hestiaweb" and reads the Docker/Classic mode from here (no secrets inside)
install -d -m 755 /etc/nexora
[ -f /etc/nexora/nexora.conf ] && chmod 644 /etc/nexora/nexora.conf
apt-mark hold hestia > /dev/null 2>&1
"$H/bin/v-nexora-migrate-keys" >> "$NX_LOG" 2>&1 && ok "Legacy API secrets hashed"
ok "NEXORA core applied"

if [ "$CATCH_UP" = yes ]; then
	# Accounts, databases and mail domains created with the outdated files miss the security
	# changes of the newer HestiaCP versions. HestiaCP's own update steps from 1.10.9 on repair
	# that. They have already run if update.sh just installed a newer HestiaCP.
	if [ "$CORE_UPDATED" != yes ] && dpkg --compare-versions "$VERSION" gt 1.10.9; then
		echo "  Applying the security changes of HestiaCP $VERSION to existing accounts, this can take some minutes..."
		"$H/bin/v-change-sys-config-value" VERSION 1.10.9
		bash /var/lib/dpkg/info/hestia.postinst configure 1.10.9 >> "$NX_LOG" 2>&1
		grep -q "^VERSION='$VERSION'" "$H/conf/hestia.conf" || {
			err "Updating the existing accounts failed, see $NX_LOG"
			exit 1
		}
		ok "Existing accounts, databases and mail domains updated"
	fi
	# Containers get the current settings, e.g. access to the databases
	for user in $("$H/bin/v-list-users" list); do
		for site in $("$H/bin/v-nexora-site" list "$user" | cut -f 1); do
			"$H/bin/v-nexora-site" rebuild "$user" "$site" >> "$NX_LOG" 2>&1 && ok "Website $site updated" || warn "Website $site could not be updated, see $NX_LOG"
		done
	done
fi
echo "$VERSION" > /etc/nexora/core-version
