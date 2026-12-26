# A server as many people leave it: password logins, a weak password, and an admin page open to everyone.
FROM ubuntu:24.04
ENV container=docker
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      systemd systemd-sysv dbus openssh-server python3 iproute2 procps \
 && rm -rf /var/lib/apt/lists/* \
 # These would act on the machine that runs the test, not on this container
 && systemctl mask systemd-sysctl systemd-modules-load systemd-udevd systemd-udev-trigger systemd-binfmt \
      systemd-timesyncd systemd-remount-fs sys-kernel-debug.mount sys-kernel-tracing.mount dev-hugepages.mount getty.target \
 && systemctl disable ssh.socket && systemctl enable ssh.service \
 && useradd -m -s /bin/bash bob && echo 'bob:password123' | chpasswd \
 && printf 'PasswordAuthentication yes\nPermitRootLogin yes\n' > /etc/ssh/sshd_config.d/50-cloud.conf
COPY page@.service /etc/systemd/system/
RUN systemctl enable page@80 page@8081
STOPSIGNAL SIGRTMIN+3
CMD ["/sbin/init"]
