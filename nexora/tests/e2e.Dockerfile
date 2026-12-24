# A fresh server in a container for the installation test (nexora/tests/e2e.sh)
ARG IMAGE=debian:12
FROM $IMAGE
ENV DEBIAN_FRONTEND=noninteractive container=docker
RUN apt-get update \
	&& apt-get install -y --no-install-recommends systemd systemd-sysv dbus iproute2 procps kmod cron sudo \
		ca-certificates git wget openssh-server lsb-release locales netcat-openbsd \
	&& systemctl mask systemd-networkd systemd-resolved systemd-udevd getty@tty1
STOPSIGNAL SIGRTMIN+3
CMD ["/sbin/init"]
