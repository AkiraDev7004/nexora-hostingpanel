#!/usr/bin/env bash
# Real installation test: runs the setup wizard and then uses the panel like a customer would.
# It installs NEXORA on THIS machine, so it only runs with NEXORA_E2E=yes on a throwaway
# server or container, see .github/workflows/nexora-install.yml.
#   e2e.sh install docker|classic   answer the setup questions
#   e2e.sh fill                     create websites, a database, mail, DNS and API keys
#   e2e.sh check docker|classic     test everything
#   e2e.sh online                   test only the login and the websites, e.g. after an update
[ "$NEXORA_E2E" = yes ] || {
	echo "This installs a hosting panel on this machine. Set NEXORA_E2E=yes to do that."
	exit 1
}
R="$(cd "$(dirname "$0")/../.." && pwd)"
B=/usr/local/hestia/bin
ADMIN="${E2E_ADMIN:-benni}"
PASS="${E2E_PASS:-MeinPasswort1!\$x}"
PANEL=https://127.0.0.1:8083
IP="$(ip -4 -o addr show scope global | awk '{split($4, a, "/"); print a[1]; exit}')"
pass=0
fail=0
check() { # NAME COMMAND [ARGS]
	local name="$1" out
	shift
	if out="$("$@" 2>&1)"; then
		echo "PASS $name"
		pass=$((pass + 1))
	else
		echo "FAIL $name"
		[ -n "$out" ] && echo "$out" | tail -n 5 | cut -c1-300 | sed 's/^/       /'
		fail=$((fail + 1))
	fi
}
result() {
	echo "---- $pass passed, $fail failed"
	[ $fail = 0 ]
}
has() { # TEXT COMMAND [ARGS]: the output contains the text
	local text="$1" out
	shift
	out="$("$@" 2>&1)"
	grep -qF -- "$text" <<< "$out" || {
		echo "$out"
		return 1
	}
}
not() { ! "$@"; }

# --- Website and panel requests ---
site() { curl -s -m 15 -H "Host: $1" "http://$IP${2:-/}"; }
JAR=/root/e2e-cookies
panel() { curl -sk -m 60 -b $JAR -c $JAR -H "Referer: $PANEL/" "$@"; }
token() { grep -oE 'name="token" value="[^"]+"' | head -n 1 | cut -d '"' -f 4; }
login() { # USER PASSWORD
	rm -f $JAR
	local t
	t="$(panel $PANEL/login/ | token)"
	t="$(panel -L --data-urlencode "token=$t" --data-urlencode "user=$1" $PANEL/login/ | token)"
	panel -L --data-urlencode "token=$t" --data-urlencode "password=$2" $PANEL/login/ | grep -q "/logout/"
}
page() { # PATH: opens without an error
	local out code
	out="$(panel -w '\n%{http_code}' "$PANEL$1")"
	code="${out##*$'\n'}"
	[ "$code" = 200 ] && ! grep -qE "Fatal error|Parse error|<b>Warning</b>|Uncaught" <<< "$out" && grep -q "/logout/" <<< "$out" || {
		echo "HTTP $code"
		grep -E "Fatal|Parse|Warning|Uncaught" <<< "$out"
		return 1
	}
}
create_site() { # the form of the Create Website page
	local t
	t="$(panel "$PANEL/add/site/" | token)"
	panel -L --data-urlencode "token=$t" -d ok=1 -d "v_type=$1" -d "v_domain=$2" -d "v_ip=$IP" -d "v_version=$3" -d v_cpu=0.5 -d v_mem=256 --data-urlencode "v_upstream=$4" "$PANEL/add/site/"
}
code() { # HTTP status of a panel request
	panel -o /dev/null -w '%{http_code}' "$@"
}
add_ssl() { # DOMAIN: with a self-signed certificate
	local d
	d="$(mktemp -d)"
	openssl req -x509 -newkey rsa:2048 -nodes -days 30 -subj "/CN=$1" -keyout "$d/$1.key" -out "$d/$1.crt" 2> /dev/null
	$B/v-add-web-domain-ssl "$ADMIN" "$1" "$d"
}
https() { curl -sk -m 15 --resolve "$1:443:$IP" "https://$1/"; }
api() { curl -sk -m 60 "$PANEL/api/" -d "access_key=$1" -d "secret_key=$2" -d "cmd=$3" -d "arg1=$4" -d "arg2=$5" -d "arg3=$6"; }

case "$1" in
	install)
		answer=y
		[ "$2" = classic ] && answer=n
		printf '%s\n' 1 "$answer" "$(hostname)" "$ADMIN" "$PASS" "$PASS" admin@example.com y | bash "$R/nexora/scripts/install.sh"
		;;
	fill)
		check "login to the panel" login "$ADMIN" "$PASS"
		for x in "php 8.3" "wordpress 8.3" "node 22" "python 3.12" "static" "proxy"; do
			read -r type version <<< "$x"
			check "create website: $type" has "$type.example.com" create_site "$type" "$type.example.com" "$version" "http://$IP:8080"
		done
		web=/home/$ADMIN/web
		echo '<?php echo "php " . PHP_MAJOR_VERSION . "." . PHP_MINOR_VERSION . " as " . posix_getuid();' > $web/php.example.com/public_html/index.php
		cat > $web/php.example.com/public_html/db.php <<- 'PHP'
			<?php
			$m = new mysqli("localhost", "kunde1_shop", "DbPassw0rd1", "kunde1_shop_1");
			$p = new PDO("mysql:host=localhost;dbname=kunde1_shop_1", "kunde1_shop", "DbPassw0rd1");
			echo "db ok ", $m->query("SELECT 1+1")->fetch_row()[0], $p->query("SELECT 2+2")->fetchColumn();
		PHP
		echo 'body{}' > $web/php.example.com/public_html/style.css
		echo 'require("http").createServer((q, r) => r.end("node " + process.version)).listen(process.env.PORT)' > $web/node.example.com/app/server.js
		cat > $web/python.example.com/app/app.py <<- 'PY'
			import http.server, os
			class H(http.server.BaseHTTPRequestHandler):
			    def do_GET(self):
			        self.send_response(200)
			        self.end_headers()
			        self.wfile.write(b"python ok")
			http.server.HTTPServer(("", int(os.environ["PORT"])), H).serve_forever()
		PY
		echo "static ok" > $web/static.example.com/public_html/index.html
		chown -R $ADMIN:$ADMIN $web/{php,static}.example.com/public_html $web/{node,python}.example.com/app
		for type in node python; do $B/v-nexora-site restart $ADMIN $type.example.com; done
		# The target of the reverse proxy website
		mkdir -p /srv/e2e && echo "proxy ok" > /srv/e2e/index.html
		systemd-run --unit=e2e-upstream --collect python3 -m http.server 8080 --bind "$IP" --directory /srv/e2e
		check "create a customer" $B/v-add-user kunde1 'Kunde1Passw0rd' kunde1@example.com
		check "create a database" $B/v-add-database kunde1 shop_1 shop 'DbPassw0rd1' mysql
		check "create a mail domain" $B/v-add-mail-domain kunde1 mail.example.com
		check "create a mailbox" $B/v-add-mail-account kunde1 mail.example.com info 'MailPassw0rd1'
		check "create a DNS zone" $B/v-add-dns-domain kunde1 zone.example.com "$IP"
		result
		;;
	check)
		sleep 5
		for s in nginx hestia mariadb exim4 dovecot named unbound; do check "service $s" systemctl is-active $s; done
		[ "$2" = docker ] && check "service docker" systemctl is-active docker
		check "core files belong to root" [ -z "$(find /usr/local/hestia/bin /usr/local/hestia/func /usr/local/hestia/web -not -user root -not -path '*/fm/*' | head -n 5)" ]
		check "NEXORA and HestiaCP have the same version" [ "$(cat /etc/nexora/core-version)" = "$(dpkg-query -W -f='${Version}' hestia | cut -d- -f1)" ]
		check "apt does not replace the NEXORA files" has hestia apt-mark showhold

		rm -f $JAR
		check "login page shows NEXORA" has "Welcome to NEXORA Panel" panel $PANEL/login/
		check "wrong password is refused" not login "$ADMIN" "wrong"
		check "login with the chosen password" login "$ADMIN" "$PASS"
		for p in /list/user/ /list/site/ /add/site/ /list/docker/ "/list/docker/?tab=images" /list/web/ /list/dns/ /list/dns-block/ /list/mail/ /list/mailcow/ /list/db/ /list/access-key/ /add/access-key/ /list/api-docs/ /list/roles/ /edit/branding/ /edit/server/ /list/server/ /list/ip/ /list/updates/ /list/log/ /list/backup/ /list/cron/; do
			check "page $p" page "$p"
		done
		if [ "$2" = docker ]; then
			check "panel shows Docker mode" not has "Classic Hosting Mode" panel "$PANEL/list/site/"
			check "containers are listed" has nx-php-example-com panel "$PANEL/list/docker/"
		else
			check "panel shows Classic mode" has "Classic Hosting Mode" panel "$PANEL/list/site/"
		fi

		check "website php" has "php 8." site php.example.com
		check "website php: static file" has "body{}" site php.example.com /style.css
		check "website php: database" has "db ok 24" site php.example.com /db.php
		wp() { site wordpress.example.com "$@"; }
		check "website wordpress: setup is reached" has "wp-admin/install.php" curl -si -m 15 -H "Host: wordpress.example.com" "http://$IP/"
		check "website wordpress: setup" has "Success" curl -s -m 60 -H "Host: wordpress.example.com" -d "weblog_title=Mein Blog" -d user_name=chef -d admin_password=ChefPassw0rd -d admin_password2=ChefPassw0rd -d admin_email=chef@example.com -d blog_public=0 "http://$IP/wp-admin/install.php?step=2"
		check "website wordpress: home page" has "Mein Blog" wp /
		check "website wordpress: image" has "PNG" wp /wp-includes/images/w-logo-blue.png
		check "website node" has "node v" site node.example.com
		check "website python" has "python ok" site python.example.com
		check "website static" has "static ok" site static.example.com
		check "website proxy" has "proxy ok" site proxy.example.com
		if [ "$2" = docker ]; then
			check "more than 30 websites are possible" has 10.200. docker network inspect nx-php-example-com-net
			for t in php node python static; do
				check "container $t is locked" [ "$(docker inspect -f '{{.HostConfig.ReadonlyRootfs}} {{.HostConfig.CapDrop}} {{.HostConfig.Privileged}}' nx-$t-example-com)" = "true [ALL] false" ]
			done
		fi
		for t in php node; do
			check "website $t: add a certificate" add_ssl $t.example.com
			sleep 3
			check "website $t over HTTPS" has "$t" https $t.example.com
		done
		check "limits can be changed" $B/v-nexora-site limits $ADMIN node.example.com 0.25 128
		check "website stop" $B/v-nexora-site stop $ADMIN node.example.com
		check "  and is offline" not has "node v" site node.example.com
		check "website start" $B/v-nexora-site start $ADMIN node.example.com
		sleep 4
		check "  and is online" has "node v" site node.example.com

		check "database: login of the customer" mysql -u kunde1_shop -p'DbPassw0rd1' -h localhost -e 'SELECT 1' kunde1_shop_1
		# shellcheck disable=SC1003
		check "database: rights for exactly one database" has 'kunde1\_shop\_1' mysql -N -r -e 'SHOW GRANTS FOR kunde1_shop@localhost'
		check "mail: settings folder is only writable by root" [ "$(stat -c '%a %U' /home/kunde1/conf/mail/mail.example.com)" = "751 root" ]
		check "mail: login to the mailbox" has "auth succeeded" doveadm auth test info@mail.example.com 'MailPassw0rd1'
		check "mail: no open relay" has "550" bash -c "printf 'EHLO x.example.org\r\nMAIL FROM:<a@example.org>\r\nRCPT TO:<b@example.net>\r\nQUIT\r\n' | timeout 20 nc $IP 25"
		check "DNS: zone answers" has "$IP" dig +short @"$IP" zone.example.com A
		check "DNS: no open resolver" has REFUSED dig @"$IP" example.com A

		check "DNS blocking: rule" $B/v-nexora-dns-block add-block tracker.example.net nxdomain '' '' all
		check "  is blocked" has NXDOMAIN dig @127.0.0.1 -p 5335 www.tracker.example.net A
		check "  is removed" $B/v-nexora-dns-block del-block tracker.example.net

		read -r key secret <<< "$($B/v-add-access-key $ADMIN nexora-admin e2e json | jq -r '"\(.ACCESS_KEY_ID // .[].ACCESS_KEY_ID) \(.SECRET_ACCESS_KEY // .[].SECRET_ACCESS_KEY)"')"
		check "API: closed for unknown servers" has "IP is not allowed" api "$key" "$secret" v-nexora-site list $ADMIN json
		$B/v-change-sys-config-value API_ALLOWED_IP 127.0.0.1
		check "API: key works" has php.example.com api "$key" "$secret" v-nexora-site list $ADMIN json
		check "API: wrong secret is refused" not has php.example.com api "$key" "${secret:0:39}x" v-nexora-site list $ADMIN json
		check "API: secret is only stored as a hash" not grep -rqF "$secret" /usr/local/hestia/data/access-keys /usr/local/hestia/log
		check "API: disabled key is refused" eval "$B/v-nexora-access-key $ADMIN $key disable && ! has php.example.com api $key '$secret' v-nexora-site list $ADMIN json"

		if ! $B/v-list-user reseller1 > /dev/null 2>&1; then
			check "reseller: create" eval "$B/v-add-user reseller1 'Reseller1Passw0rd' r@example.com && $B/v-nexora-set-role reseller1 reseller default"
			check "reseller: create a customer" $B/v-nexora-reseller add-customer reseller1 kunde2 'Kunde2Passw0rd' k2@example.com default
		fi
		check "reseller: customers of others are protected" not $B/v-nexora-reseller suspend reseller1 kunde1
		check "reseller: login" login reseller1 'Reseller1Passw0rd'
		check "reseller: customer list" has kunde2 panel "$PANEL/list/customers/"
		check "reseller: no access to the admin pages" not has kunde1 panel "$PANEL/list/roles/"
		t="$(panel "$PANEL/list/customers/" | token)"
		check "reseller: log in as the customer" has kunde2 panel -L "$PANEL/login/customer/?user=kunde2&token=$t"
		login reseller1 'Reseller1Passw0rd'
		t="$(panel "$PANEL/list/customers/" | token)"
		check "reseller: not as the customer of somebody else" [ "$(code "$PANEL/login/customer/?user=kunde1&token=$t")" = 403 ]
		check "reseller: not as the administrator" [ "$(code "$PANEL/login/customer/?user=$ADMIN&token=$t")" = 403 ]

		check "rebuild all websites" $B/v-rebuild-web-domains $ADMIN yes
		sleep 5
		for t in php node python static proxy; do check "  $t is online" has "$t" site $t.example.com; done

		check "customers cannot create a reverse proxy" not $B/v-nexora-site add kunde1 evil.example.com proxy "$IP" '' 1 256 http://127.0.0.1:8083
		check "customer website" $B/v-nexora-site add kunde1 kunde1.example.com node "$IP" 22 0.5 256
		check "delete a website in the HestiaCP list" $B/v-delete-web-domain $ADMIN node.example.com
		check "delete a customer" $B/v-delete-user kunde1
		running() {
			docker ps -a --format '{{.Names}}'
			ls /etc/systemd/system
		}
		check "  their containers and services are gone" not eval 'running 2> /dev/null | grep -E "nx-(node|kunde1)-example-com"'
		result
		;;
	online)
		sleep 5
		check "login to the panel" login "$ADMIN" "$PASS"
		check "page /list/site/" page /list/site/
		for t in php python static proxy; do check "website $t is online" has "$t" site $t.example.com; done
		check "website wordpress is online" has "Mein Blog" site wordpress.example.com
		result
		;;
	*) echo "Usage: $0 install|fill|check|online [docker|classic]" ;;
esac
