#!/usr/bin/env bash
# Tests for the setup wizard (install.sh): the questions, the answers and what is done with
# them. The wizard runs in a temporary copy with other paths. The HestiaCP core and all
# commands that change the system are stubs, so this is safe on every machine.
R="$(cd "$(dirname "$0")/../.." && pwd)"
W="$(mktemp -d)"
trap 'rm -rf "$W"' EXIT
pass=0
fail=0
check() { # NAME COMMAND [ARGS]
	local name="$1"
	shift
	if "$@" > /dev/null 2>&1; then
		echo "PASS $name"
		pass=$((pass + 1))
	else
		echo "FAIL $name"
		fail=$((fail + 1))
	fi
}
not() { ! "$@"; }
equal() { [ "$1" = "$2" ]; }

# --- Rules for the answers ---
NX_LOG="$W/lib.log"
. "$R/nexora/scripts/lib.sh"
for x in panel.example.com a.example.de my-panel.host-1.example.com; do check "host ok: $x" valid_hostname "$x"; done
for x in "" nexora example.com -a.example.com panel.-x.com 192.168.1.10 "a b.example.com" "x';id;'.example.com" 'x$(id).example.com'; do
	check "host rejected: $x" not valid_hostname "$x"
done
for x in me@example.com a.b+c@mail.example.co.uk; do check "e-mail ok: $x" valid_email "$x"; done
for x in "" me me@localhost "me@example.com'" "a b@example.com"; do check "e-mail rejected: $x" not valid_email "$x"; done
for x in nexadmin benni my-admin adm1n b2 "$(printf 'a%.0s' {1..30})"; do check "admin name ok: $x" valid_admin_name "$x"; done
for x in "" a Benni 1admin admin- "my admin" root mysql docker hestiaweb www-data "x';id;'" "$(printf 'a%.0s' {1..31})"; do
	check "admin name rejected: $x" not valid_admin_name "$x"
done
for x in Passw0rd "My long pass phrase 1" "It's:\"9\"&co\\!" "-rf \$HOME 1A"; do check "password ok: $x" valid_admin_password "$x"; done
for x in Short1 alllowercase1 ALLUPPERCASE1 NoNumberHere "Pässw0rd123" " Leading1space" "Trailing1space " $'Arrow\e[D1key' /tmp/Passw0rd1; do
	check "password rejected: ${x//$'\e'/^[}" not valid_admin_password "$x"
done

# --- HestiaCP is newer than our copy ---
g() { git -c user.name=test -c user.email=test@localhost -c init.defaultBranch=main -C "$@"; }
main_sh() { # the file that both sides change, $1 = NEXORA's part, $2 = HestiaCP's part
	printf '%s\n' "login() { echo $1; }" "" "" "" "same() { echo same; }" "" "" "" "backup() { echo $2; }" > func/main.sh
}
release() { # VERSION CONTENT_1 CONTENT_2: a new HestiaCP version
	(cd "$W/hestiacp" && main_sh "$2" "$3" && echo "Version: $1" > src/deb/hestia/control && g . commit -qam "$1" && g . tag "$1")
}
mkdir -p "$W/hestiacp"/{func,bin,src/deb/hestia}
g "$W/hestiacp" init -q
(cd "$W/hestiacp" && main_sh old old && echo "Version: 1.0.0" > src/deb/hestia/control && echo "echo x" > bin/v-x && g . add -A && g . commit -qm base)
g "$W" clone -q hestiacp nexora 2> /dev/null
(cd "$W/nexora" && main_sh nexora old && echo "echo nexora" > bin/v-nexora && g . add -A && g . commit -qm nexora)
release 1.0.1 old security-fix
release 1.0.2 other-login security-fix
release 1.0.3 old "broken ("
CORE_REPO="$W/hestiacp"
prepare() { # NEXORA VERSION EXPECTED_LOGIN EXPECTED_BACKUP
	core_prepare "$1" "$2" && [ "$(. "$CORE_SOURCE/func/main.sh" && login && backup)" = "$3"$'\n'"$4" ] && [ -e "$CORE_SOURCE/bin/v-nexora" ]
	local rc=$?
	core_cleanup "$1"
	return $rc
}
check "same HestiaCP version: our files" prepare "$W/nexora" 1.0.0 nexora old
check "newer HestiaCP: its fixes and our changes" prepare "$W/nexora" 1.0.1 nexora security-fix
check "newer HestiaCP changed the same line: ours stays, its fixes too" prepare "$W/nexora" 1.0.2 nexora security-fix
check "newer HestiaCP: result is not valid" not prepare "$W/nexora" 1.0.3 nexora "broken ("
check "newer HestiaCP: unknown version" not prepare "$W/nexora" 9.9.9 nexora old
check "older HestiaCP than our copy" not prepare "$W/nexora" 0.9.0 nexora old
g "$W" clone -q --depth 1 "file://$W/nexora" shallow
check "newer HestiaCP with a shallow download of NEXORA" prepare "$W/shallow" 1.0.1 nexora security-fix
check "nothing is left behind" equal "$(git -C "$W/nexora" status --short)$(git -C "$W/nexora" worktree list | wc -l)" 1

# --- The whole wizard ---
# All commands of this machine except Docker, so the tests decide whether Docker is there
mkdir "$W/sys"
for dir in /usr/local/sbin /usr/local/bin /usr/sbin /usr/bin /sbin /bin; do
	find "$dir/" -maxdepth 1 \( -type f -o -type l \) -exec ln -st "$W/sys" {} + 2> /dev/null
done
rm -f "$W/sys/docker"
stub() { # FILE, content on stdin
	{
		echo '#!/bin/bash'
		cat
	} > "$1"
	chmod +x "$1"
}
# $1 = state of the server: "clean", "docker" (already installed), "broken" (Docker does not
# work here) or "panel" (already installed). The answers come over stdin.
wizard() {
	T="$W/run"
	rm -rf "$T"
	mkdir -p "$T/repo/nexora" "$T/repo/install" "$T/bin" "$T/root" "$T/local"
	cp -r "$R/nexora/scripts" "$T/repo/nexora/"
	sed -i "s#/usr/local/hestia#$T/hestia#g; s#/usr/local/nexora#$T/local/nexora#g; s#/etc/nexora#$T/etc-nexora#g
		s#/root/\.nexora-admin#$T/root/.nexora-admin#g; s#/etc/os-release#$T/os-release#g; s#/etc/unbound#$T/unbound#g
		s#/etc/apt/#$T/apt/#g; s#/var/log/nexora#$T/log#g" "$T"/repo/nexora/scripts/*.sh
	printf 'ID=debian\nVERSION_ID="12"\nVERSION_CODENAME=bookworm\nPRETTY_NAME="Debian 12"\n' > "$T/os-release"
	echo "echo sync-core >> '$T/calls'" | stub "$T/repo/nexora/scripts/sync-core.sh"
	echo "echo systemctl \"\$@\" >> '$T/calls'" | stub "$T/bin/systemctl"
	echo "echo mailserver.localdomain" | stub "$T/bin/hostname"
	echo 'while [ $# -gt 0 ]; do [ "$1" = -o ] && echo key > "$2"; shift; done' | stub "$T/bin/curl"
	stub "$T/docker" << STUB
echo docker "\$@" >> '$T/calls'
[ "$1" = broken ] && exit 1
echo ok
STUB
	[ "$1" = docker ] && cp "$T/docker" "$T/bin/docker"
	# Installing docker-ce puts the Docker stub in place
	stub "$T/bin/apt-get" << STUB
echo apt-get "\$@" >> '$T/calls'
[[ "\$*" == *docker-ce* ]] && cp '$T/docker' '$T/bin/docker'
exit 0
STUB
	stub "$T/repo/install/hst-install.sh" << STUB
printf '%s\n' "\$@" > '$T/core-args'
mkdir -p '$T/hestia/bin'
printf '#!/bin/bash\n' > '$T/hestia/bin/v-change-sys-config-value'
printf '#!/bin/bash\necho "\$*" > %s\ncat > %s\n' '$T/pw-user' '$T/pw-stdin' > '$T/hestia/bin/v-change-user-password'
chmod +x '$T'/hestia/bin/*
STUB
	[ "$1" = panel ] && mkdir "$T/hestia"
	env -i HOME="$T/root" TERM=dumb PATH="$T/bin:$W/sys" timeout 30 bash "$T/repo/nexora/scripts/install.sh" > "$T/out" 2>&1
}
core_arg() { grep -xF -A1 -e "$1" "$T/core-args" | tail -n 1; }
has() { grep -qF -e "$1" "$T/$2"; }

if [ "$(id -u)" = 0 ]; then
	secret="My\$ecret:\"1'\\"
	wizard clean <<< "1
y
panel.example.com
Benni
$secret
$secret
me@example.com
y"
	check "docker yes, own admin: finished" equal "$?" 0
	check "  docker is explained, installed and tested" eval 'has "With Docker your server is more secure" out && has "install docker-ce" calls && has "docker run" calls'
	check "  docker mode is active" has MODE=docker etc-nexora/nexora.conf
	check "  the core got the admin name" equal "$(core_arg --username)" benni
	check "  the core did not get the password" not grep -rqF ecret "$T/core-args"
	check "  the password was set over stdin" equal "$(cat "$T/pw-user"):$(cat "$T/pw-stdin")" "benni:$secret"
	check "  the password is not on the screen, in the log or in a file" not grep -rqF ecret "$T/out" "$T/log" "$T/etc-nexora" "$T/root" "$T/calls"
	check "  no password file" not test -e "$T/root/.nexora-admin"

	wizard clean <<< $'1\nn\npanel.example.com\n\n\nme@example.com\ny'
	check "docker no, no own admin: finished" equal "$?" 0
	check "  docker was not installed" not has docker calls
	check "  classic mode is active" eval 'has MODE=classic etc-nexora/nexora.conf && has DOCKER=no etc-nexora/nexora.conf'
	check "  default admin name" equal "$(core_arg --username)" nexadmin
	check "  random password, only root can read it" eval 'has "password=$(core_arg --password)" root/.nexora-admin && [ "$(stat -c %a "$T/root/.nexora-admin")" = 600 ]'
	check "  random password is not on the screen or in the log" not grep -rqF "$(core_arg --password)" "$T/out" "$T/log"

	wizard docker <<< $'1\nn\npanel.example.com\n\n\nme@example.com\ny'
	check "docker is there but not wanted: not used, not changed" eval 'has MODE=classic etc-nexora/nexora.conf && ! has "docker run" calls && ! has "able --now docker" calls'

	wizard broken <<< $'1\ny\npanel.example.com\n\n\nme@example.com\ny'
	check "docker does not work here: classic mode, service is stopped" eval 'has MODE=classic etc-nexora/nexora.conf && has "Docker is not available on this system" out && has "disable --now docker" calls'

	wizard docker <<< $'9\n1\nmaybe\ny\nNexora\nexample.com\npanel.example.com\nroot\nbenni\nweak\nPassw0rd1\nPassw0rd2\nPassw0rd1\nPassw0rd1\nnope\nme@example.com\ny'
	check "wrong answers are asked again" equal "$(core_arg --hostname) $(core_arg --username) $(core_arg --email) $(cat "$T/pw-stdin")" "panel.example.com benni me@example.com Passw0rd1"

	wizard docker <<< $'1\ny\npanel.example.com\n\n\nme@example.com\n'
	check "nothing is installed without the final yes" not test -e "$T/core-args"
	wizard docker <<< $'1\ny'
	check "stops when the input ends" equal "$? $(ls "$T/core-args" 2> /dev/null)" "1 "
	wizard panel <<< 1
	check "existing panel: stops before the questions" eval 'has "already installed on this server" out && [ ! -e "$T/core-args" ]'
fi
echo "---- setup: $pass passed, $fail failed"
[ $fail = 0 ]
