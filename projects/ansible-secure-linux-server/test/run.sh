#!/usr/bin/env bash
# Attacks a badly set up server, secures it with the playbook, then attacks it again.
# Removes everything it created when it finishes.
set -euo pipefail
cd "$(dirname "$0")"

export COMPOSE_PROJECT_NAME=secure-server-test
dc() { docker compose "$@"; }
trap 'dc down -v --remove-orphans >/dev/null 2>&1' EXIT
step() { printf "\n==> %s (%ss)\n" "$*" "$SECONDS"; }
fail() { echo "FAILED: $*" >&2; exit 1; }
SSH="ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=4"
with_password() { dc exec -T "${1:-attacker}" timeout 8 sshpass -p password123 $SSH -o PubkeyAuthentication=no bob@server id; }
with_key() { dc exec -T control $SSH -i /keys/id -o BatchMode=yes "$1@server" "${2:-id -un}"; }
page() { dc exec -T attacker python -c "import urllib.request as u; u.urlopen('http://server:$1', timeout=4)" 2>/dev/null; }
playbook() {
  dc exec -T control ansible-playbook playbook.yml -i server, --key-file /keys/id -u "$1" \
    -e '{"secure_server_admin_public_keys": ["'"$KEY"'"], "secure_server_allowed_tcp_ports": [80]}' "${@:2}"
}

step "Start a server that was never secured"
dc up -d --build --wait
dc exec -T control ssh-keygen -q -t ed25519 -N '' -f /keys/id
KEY=$(dc exec -T control cat /keys/id.pub)
dc exec -T server sh -c 'mkdir -p -m 700 /root/.ssh && cp /keys/id.pub /root/.ssh/authorized_keys'
for _ in $(seq 20); do page 80 && with_key root >/dev/null 2>&1 && break; sleep 1; done

step "Attack it"
with_password >/dev/null || fail "the test server should accept the weak password"
echo "logged in with a weak password"
page 8081 || fail "the test server should show its admin page"
echo "opened the admin page"

step "Check the playbook"
dc exec -T control ansible-lint --offline -q playbook.yml

step "Without a key, it must refuse and change nothing"
if dc exec -T control ansible-playbook playbook.yml -i server, --key-file /keys/id -u root >/dev/null 2>&1; then
  fail "it would have locked everyone out"
fi
with_password >/dev/null || fail "the refused run changed the server"
echo ok

step "Secure it"
playbook root

step "Attack it again"
if with_password >/dev/null 2>&1; then fail "the weak password still works"; fi
echo "password refused"
if with_key root >/dev/null 2>&1; then fail "root can still log in"; fi
echo "root refused, even with the right key"
if page 8081; then fail "the admin page is still open"; fi
echo "admin page closed"
page 80 || fail "the website is no longer reachable"
[ "$(with_key deploy)" = deploy ] || fail "the admin cannot log in"
echo "website and admin still work"

step "Keep guessing passwords"
# The block cuts a login that is in progress, so each attempt has a time limit
for _ in $(seq 8); do with_password >/dev/null 2>&1 || true; done
sleep 2
if dc exec -T attacker nc -z -w 3 server 22; then fail "the attacker was not blocked"; fi
[ "$(with_key deploy)" = deploy ] || fail "the admin was blocked too"
echo "attacker blocked, admin still in"

step "Run it again: nothing may change"
again=$(playbook deploy)
tail -n 2 <<<"$again"
grep -q 'changed=0 .*failed=0' <<<"$again" || fail "the second run changed something"

step "Restart the server: the protection must come back"
dc restart server >/dev/null 2>&1
for _ in $(seq 20); do with_key deploy >/dev/null 2>&1 && break; sleep 1; done
page 80 || fail "the website did not come back"
if page 8081; then fail "the firewall did not come back"; fi
with_key deploy "sudo systemctl is-active nftables fail2ban"
