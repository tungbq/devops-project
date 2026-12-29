# Secure a Linux server with Ansible

For a server that was set up quickly and is now open to the internet.

## The problem

New servers often accept passwords, let root log in, and expose every program that listens on a port. Bots try passwords within minutes. Fixing it by hand is easy to get wrong, and one mistake locks you out.

## What this delivers

- Logins with SSH keys only, for one admin user. Root cannot log in
- A firewall that closes every port except SSH and the ones you list
- Addresses that keep guessing passwords are blocked
- Security updates installed every day
- No lockout: the playbook logs in as the new admin first, and stops if that fails
- Proof in CI: a badly set up server is attacked, secured, then attacked again

```mermaid
flowchart LR
  A[Attacker] -- password, root, admin page --> F{Firewall and SSH}
  F -- refused, then blocked --> A
  U[Visitor] -- 80, 443 --> F --> W[Website]
  D[Admin with a key] --> F --> S[Server]
```

## Run it

The test needs Docker with Compose.

```bash
test/run.sh      # attack, secure, attack again, run twice, restart, clean up
```

For a real server, with Ansible installed (Debian or Ubuntu):

```bash
cp inventory.example.ini inventory.ini      # your server, your public key, your open ports
ansible-playbook -i inventory.ini playbook.yml
```

Keep your current session open until you have logged in as `deploy` from a second window. Later runs use that user, because root can no longer log in.

All settings are in [defaults](./roles/secure_server/defaults/main.yml).

## Before production

- The test server is a container running systemd, not a full virtual machine. Try the playbook on a copy of your server first.
- Docker opens its published ports past this firewall. Publish them on `127.0.0.1` and put a reverse proxy in front.
- Choose a time for automatic restarts, or kernel updates never become active.
- Add backups and monitoring: this protects the server, it does not watch it.
