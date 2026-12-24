#!/usr/bin/env bash
# Updates NEXORA and HestiaCP. The hestia package is held, so its updates only arrive here.
. "$(dirname "$(readlink -f "$0")")/lib.sh"
need_root
D="$(dirname "$(readlink -f "$0")")"
ROOT="$(readlink -f "$D/../..")"
export DEBIAN_FRONTEND=noninteractive
if [ "$1" != --continue ]; then
	logo
	step 1 3 "Updating NEXORA"
	core_git "$ROOT" pull --ff-only >> "$NX_LOG" 2>&1 && ok "Sources updated" || warn "git pull skipped"
	# Go on with the script that was just downloaded
	exec bash "$D/update.sh" --continue
fi

step 2 3 "Updating HestiaCP"
apt-get -qq update >> "$NX_LOG" 2>&1
OLD="$(core_installed)"
NEW="$(LC_ALL=C apt-cache policy hestia | awk '/Candidate:/ {print $2}' | core_version)"
if [ -n "$NEW" ] && dpkg --compare-versions "$NEW" gt "$OLD"; then
	# Only update when NEXORA can be combined with the new version
	if core_prepare "$ROOT" "$NEW"; then
		apt-mark unhold hestia > /dev/null
		# Also run the update steps that were missed, see core_outdated
		core_outdated && /usr/local/hestia/bin/v-change-sys-config-value VERSION 1.10.9
		if apt-get -y -qq -o Dpkg::Options::=--force-confold install hestia >> "$NX_LOG" 2>&1; then
			ok "HestiaCP $OLD -> $NEW"
			export CORE_UPDATED=yes
		else
			err "The update to HestiaCP $NEW failed, see $NX_LOG"
		fi
		apt-mark hold hestia > /dev/null
	else
		warn "HestiaCP $NEW does not fit to this NEXORA version yet, staying on $OLD"
	fi
	core_cleanup "$ROOT"
else
	ok "HestiaCP $OLD is up to date"
fi
apt-get -y -qq install --only-upgrade hestia-nginx hestia-php >> "$NX_LOG" 2>&1

step 3 3 "Applying NEXORA"
"$D/sync-core.sh"
