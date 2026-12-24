# temporary: scenarios for the update to HestiaCP 1.10.11
cd /root/nexora-hostingpanel
E2E=/src/nexora/tests/e2e.sh
git config --global safe.directory '*'
case "$SCENARIO" in bats*) export E2E_ADMIN=admin E2E_PASS=Password123 ;; update*) export E2E_ADMIN=nexadmin E2E_PASS='AltesPasswort1' ;; esac
case "$1" in
	setup)
		case "$SCENARIO" in
			install | bats)
				bash nexora/tests/e2e.sh install $MODE
				;;
			bats-upstream)
				git worktree add -q /root/up 7f61ab55a
				bash /root/up/install/hst-install.sh --interactive no --force --hostname panel.example.com --email admin@example.com --username admin --password Password123 --apache no --phpfpm yes --multiphp yes --mysql yes --postgresql no --named yes --exim yes --dovecot yes --clamav no --spamassassin no --iptables yes --fail2ban yes --api yes 2>&1 | tail -n 30
				;;
			merge)
				# NEXORA that is still based on 1.10.9, while HestiaCP 1.10.11 gets installed
				git checkout -q -b old-base 24fa047 && git -c user.name=x -c user.email=x@x cherry-pick $WIP | tail -1
				grep Version src/deb/hestia/control
				bash nexora/tests/e2e.sh install $MODE
				;;
			update*)
				if [ "$SCENARIO" = update-docker-io ]; then
					apt-get -qq update && apt-get install -y -qq docker.io > /dev/null 2>&1; systemctl enable --now docker; docker --version
				else
					(. /src/nexora/scripts/lib.sh && setup_docker)
				fi
				git reset -q --hard 28e2a7a
				printf '%s\n' 1 panel.example.com admin@example.com y | bash nexora/scripts/install.sh
				printf '%s\n' "$E2E_PASS" | /usr/local/hestia/bin/v-change-user-password nexadmin
				;;
		esac
		[[ "$SCENARIO" == bats* ]] || bash $E2E fill
		;;
	check)
		case "$SCENARIO" in
			update*)
				echo "--- before the update"
				stat -c '%a %U:%G %n' /home/kunde1/conf/mail/mail.example.com
				mysql -N -e 'SHOW GRANTS FOR kunde1_shop@localhost'
				grep -c "is_backup_format_valid" /usr/local/hestia/func/main.sh
				[ "$SCENARIO" != update-old-script ] && git pull 2>&1 | tail -1
				time bash nexora/scripts/update.sh
				echo "update exit: $?"
				echo "--- after the update"
				stat -c '%a %U:%G %n' /home/kunde1/conf/mail/mail.example.com
				mysql -N -e 'SHOW GRANTS FOR kunde1_shop@localhost'
				;;
		esac
		if [[ "$SCENARIO" == bats* ]]; then
			export LANG=C.UTF-8 LC_ALL=C.UTF-8
			/src/test/test_helper/bats-core/install.sh /usr/local > /dev/null
			echo "127.0.0.1 test.hestia.com" >> /etc/hosts
			cd /src && . /etc/profile.d/hestia.sh
			for t in mysql_grants test restore checks; do
				timeout 2400 bats test/$t.bats > /root/bats-$t.log 2>&1
				echo "=== $t: $(grep -c '^ok ' /root/bats-$t.log) ok, $(grep -c '^not ok ' /root/bats-$t.log) not ok, $(grep -c '# skip' /root/bats-$t.log) skipped"
				grep '^not ok ' /root/bats-$t.log
			done
			echo "=== details"
			grep -h -A14 '^not ok ' /root/bats-*.log | head -n 400
			exit 0
		fi
		bash $E2E check $MODE
		;;
	logs)
		echo "=== nexora log"
		tail -n 80 /var/log/nexora/install.log
		echo "=== hestia install log"
		tail -n 15 /root/hst_install_backups/*.log
		echo "=== hestia error.log"
		tail -n 40 /usr/local/hestia/log/error.log
		echo "=== panel errors"
		tail -n 40 /var/log/hestia/nginx-error.log /usr/local/hestia/php/var/log/*.log 2> /dev/null
		echo "=== docker"
		docker ps -a
		docker ps -aq | xargs -r -n1 docker logs --tail 5
		for u in /etc/systemd/system/nx-*.service; do journalctl --no-pager -n 12 -u "$(basename $u)"; done
		echo "=== failed units"
		systemctl --failed --no-pager
		ls -la /home/*/web/php.example.com /home/*/web/php.example.com/public_html
		;;
esac
