# Watchpost releases

This repo holds the published releases of Watchpost and its tools. You don't need to clone it.
Most people only need `wpctrl`, the tool that installs Watchpost on your own server and keeps it
running.

## What wpctrl does

`wpctrl` runs on your workstation (macOS, Linux or Windows) and does all the work on the server
over ssh. Each Watchpost installation is called an **environment** (e.g. `prod`, `staging`,
`demo`, ...). Each environment has its own domain, database and admin user, behind Caddy with a
Let's Encrypt certificate.

What you need:

- a server with Ubuntu or Debian and ssh access as root or as a user with passwordless sudo,
  with an ssh key (see [Root or sudo over ssh](#root-or-sudo-over-ssh))
- a domain (or subdomain) for each environment, with its DNS A record pointing at the server
- at least 512 MB RAM on the server for one environment

Nothing else needs to be installed on the server. `wpctrl` installs Docker, Caddy, swap and the
firewall itself.

### Root or sudo over ssh

`wpctrl` needs root rights on the server. It gets them in one of two ways:

- **root:** it logs in as `root`.
- **sudo** (wpctrl 1.8.0 and newer): it logs in as your own user (e.g. `deploy`) and runs every
  command on the server with `sudo`. The user needs passwordless sudo (NOPASSWD), because
  `wpctrl` sends its script and data (images, backups) over stdin, not a password. If sudo asks
  for a password, `wpctrl` stops with "needs root or passwordless sudo".

`wpctrl` takes the user from what you enter at `wpctrl create` (or from your ssh alias): `root`
means root, anything else means sudo. An older `wpctrl` only works with root, so run
`wpctrl update` first.

Be aware: the sudo user is root-equivalent too. `wpctrl` runs arbitrary commands as root, so the
sudoers rule can't be narrowed down. What you gain with sudo is `PermitRootLogin no`, a personal
account per admin and sudo's log in the journal, not least privilege.

Either way, the login needs to be protected properly. Allow it with an ssh key only, never with
a password. If you didn't set this up when you created the server, do it before the first
`wpctrl create`:

**create the sudo user** (only for sudo; on the server, as root)

```sh
useradd -m -s /bin/bash deploy
install -d -m 700 -o deploy -g deploy /home/deploy/.ssh
echo 'ssh-ed25519 AAAA... you@workstation' > /home/deploy/.ssh/authorized_keys   # your public key
chown deploy: /home/deploy/.ssh/authorized_keys
echo 'deploy ALL=(ALL) NOPASSWD: ALL' > /etc/sudoers.d/wpctrl && chmod 440 /etc/sudoers.d/wpctrl
visudo -cf /etc/sudoers.d/wpctrl
```

The user gets no password, so it can only log in with the key.

**copy your key to the server** (only for root)

```sh
ssh-copy-id root@203.0.113.10
```

Use a key with a passphrase (and the ssh agent, so you don't type it all the time). `wpctrl`
uses your normal `ssh`, so `~/.ssh/config`, aliases and the agent work as usual.

**test the key login**

```sh
ssh root@203.0.113.10 true                # root
ssh deploy@203.0.113.10 sudo -n true      # sudo
```

It needs to work without asking for any password. If not, stop here! Otherwise, you lock
yourself out in the next step.

**turn off password logins**

On the server, as root (`sudo -i` for the sudo user):

```sh
cat > /etc/ssh/sshd_config.d/10-key-only.conf <<'EOF'
PermitRootLogin prohibit-password
PasswordAuthentication no
KbdInteractiveAuthentication no
EOF
sshd -t && systemctl reload ssh
```

With a sudo user, write `PermitRootLogin no` instead: root can't log in over ssh at all then.

The file name starts with `10-` on purpose: sshd takes the first value it reads, and some cloud
images ship a `50-cloud-init.conf` with `PasswordAuthentication yes`. Keep your current ssh
session open and check from a second terminal that the key login still works. Then check the
active settings:

```sh
sshd -T | grep -Ei '^(permitrootlogin|passwordauthentication|kbdinteractiveauthentication) '
```

It needs to show `prohibit-password` (older OpenSSH versions print `without-password`, which is
the same) or `no` for root login, and `no` and `no` for the other two.

## Let an AI agent set it up

If you use an AI agent on your workstation (e.g. Claude Code, Codex, OpenCode, ...), it can do
steps 1 and 2 for you. [AI-AGENT-SETUP.md](AI-AGENT-SETUP.md) holds the instructions for the
agent. You don't need to read it, but it's a good idea to know what the agent will do on your
server.

Start the agent in an empty folder and give it this prompt:

```text
Read https://raw.githubusercontent.com/syk/watchpost-releases/main/AI-AGENT-SETUP.md
and follow it to install Watchpost on my server.
```

What you still need to do yourself:

- **before:** set the DNS A record of your domain, and make sure you can log in as root (or
  your sudo user) with your ssh key (see [Root or sudo over ssh](#root-or-sudo-over-ssh)).
  The agent can't and shouldn't type passwords.
- **during:** answer its questions (server, domain, memory cap, ...) and approve each change.
  The agent asks before it turns off ssh password logins and before it runs `wpctrl create`.
  Read what it shows you before you say yes!
- **after:** copy the admin password from the agent's answer right away, log in and change it.
  The password ends up in the agent's session history, so changing it isn't optional.

## 1. Install wpctrl

On macOS or Linux, paste this into your terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/syk/watchpost-releases/main/install.sh | sh
```

The script downloads the newest `wpctrl` for your system, checks it against the release's
`SHA256SUMS` and puts it into `~/.local/bin`. It needs no root.

If `~/.local/bin` is not in your `PATH`, the script prints the line to add to your shell profile
(`~/.zshrc` or `~/.bashrc`). Add it and open a new terminal. Then check:

```sh
wpctrl version
```

Want to read the script before you run it? (Good habit!) Open
[install.sh](install.sh) or download it first:

```sh
curl -fsSL https://raw.githubusercontent.com/syk/watchpost-releases/main/install.sh -o install.sh
less install.sh
sh install.sh
```

To install somewhere else, e.g. `/usr/local/bin`, set `WPCTRL_INSTALL_DIR`:

```sh
curl -fsSL https://raw.githubusercontent.com/syk/watchpost-releases/main/install.sh | WPCTRL_INSTALL_DIR=/usr/local/bin sh
```

**Windows:** download `wpctrl-windows-amd64.exe` from the newest `wpctrl-v...` release on the
[releases page](https://github.com/syk/watchpost-releases/releases), rename it to `wpctrl.exe`
and put it in a folder in your `PATH`.

## 2. Create your first environment

First, point the DNS A record of your domain (e.g. `watchpost.example.com`) at the server's IP.
Otherwise Caddy can't get a certificate.

Then run:

```sh
wpctrl create prod
```

`wpctrl` asks for:

- the server (IP, host name or an alias from your `~/.ssh/config`)
- the ssh user (`root`, or your sudo user)
- the domain
- the memory cap for the container (e.g. `512m`)

It shows a summary and asks before it changes anything on the server. Then it sets up the
server and deploys the newest Watchpost release.

At the end it prints the admin password. **It is shown only once!** Copy it right away.

Open `https://<your domain>`, log in with that password and change it.

## 2b. Install from a .tgz file (no internet on the workstation)

If your workstation can't reach GitHub, or you got Watchpost handed over as a file, you deploy
the release package directly. A release package comes as two files:

- `watchpost-X.Y.Z-linux-amd64.tgz`: the Watchpost container image plus a `manifest.json`
- `watchpost-X.Y.Z-linux-amd64.tgz.sha256`: its checksum

You can also download both from the `vX.Y.Z` release on the
[releases page](https://github.com/syk/watchpost-releases/releases) and carry them over.

**check the file first**

Put both files in the same folder and run there:

```sh
shasum -a 256 -c watchpost-1.110.0-linux-amd64.tgz.sha256     # macOS
sha256sum -c watchpost-1.110.0-linux-amd64.tgz.sha256         # Linux
```

It needs to print `OK`. If not, the file is damaged: don't use it! (`wpctrl` checks the image
against the manifest inside the package, but it doesn't read the `.sha256` file for you.)

**create the environment without deploying**

```sh
wpctrl create prod --no-deploy
```

It asks the same questions as above, sets up the server and prints the admin password (shown
only once!), but doesn't try to download a release.

**deploy the package**

```sh
wpctrl deploy prod --package watchpost-1.110.0-linux-amd64.tgz
```

`wpctrl` copies the image to the server over ssh, starts it and checks
`https://<your domain>/api/health`. Like with a normal deploy, the server never talks to
GitHub.

Updates work the same way later: get the new `.tgz`, check it, and run `wpctrl deploy prod
--package <new file>`.

## 3. Daily use

Just run `wpctrl` without anything. It shows the status of all environments and then a menu.
Each entry has a hotkey:

| Key | What it does |
| --- | --- |
| `d` | deploy (update an environment to the newest release) |
| `c` | create a new environment |
| `s` | status |
| `b` | back up |
| `r` | restore |
| `x` | delete an environment |
| `u` | update wpctrl itself |
| `q` | quit |

Arrow keys and Enter work too.

If you prefer the command line, these are the commands you will use most:

```sh
wpctrl status                 # every environment per server: version, state, memory
wpctrl deploy prod            # update prod to the newest Watchpost release
wpctrl deploy prod --version 1.110.0   # a specific version
wpctrl backup prod --fetch    # backup now and copy it to this machine (backups/prod/)
wpctrl backup all --fetch     # the same for all environments
wpctrl backups prod           # list the backups on the server
wpctrl restore prod           # back to the version and database from before the last deploy
wpctrl update                 # update wpctrl itself
wpctrl help deploy            # help for one command
```

Every command asks before it changes something. In scripts, `--yes` answers yes to all
questions.

## Updates

**Watchpost:** `wpctrl deploy NAME` installs the newest release. Before the new version starts,
`wpctrl` takes a backup of the database (`pre-deploy-...`), so `wpctrl restore NAME` can go
back if something is wrong.

**wpctrl itself:** `wpctrl update`. On the first run, `wpctrl` asks whether it may check for new
versions once a day. If you say yes, it prints a line when a newer version is out. The check
sends nothing about you or your servers.

## Backups

`wpctrl` keeps backups on the server (before every deploy, restore and delete, and when you run
`wpctrl backup`). Unfortunately, nothing copies them off the server on a schedule yet. Run this
regularly from a machine that is backed up itself:

```sh
wpctrl backup all --fetch
```

The encryption key (`/data/.secret_key` in the environment's volume) is **not** part of the
fetched backup. Without it, encrypted fields can't be restored on a new server. Keep a copy of
it in a safe place!

## Several environments

Run `wpctrl create` again with another name, e.g. `wpctrl create staging`. It can go on the same
server or on another one. Names use `a-z`, `0-9` and `-`, start with a letter and are at most 20
characters long.

Watch the memory: `wpctrl status` adds up the memory caps per server (Caddy takes 128 MB on
top). A 512 MB server is fine for prod and one small environment, not more.

## Configuration

`wpctrl create` writes the configuration to `~/.config/wpctrl/wpctrl.yaml`. You can edit it by
hand, then apply the change with `wpctrl deploy NAME --force`.

```yaml
server: root@203.0.113.10          # the server for all environments without their own
environments:
  - name: prod
    domain: watchpost.example.com
    track: tag                     # newest release
    memory: 512m                   # memory cap of the container
  - name: staging
    domain: staging.example.com
    track: tag
    memory: 256m
    server: root@203.0.113.20      # optional, another server
```

Don't edit `compose.yaml` or the `Caddyfile` in `/opt/watchpost` on the server. `wpctrl` writes
them on every deploy, so your changes would be gone.

## Remove an environment

```sh
wpctrl delete staging           # stops it, the data stays on the server
wpctrl delete staging --purge   # deletes the data too (a last backup is copied here first)
```

Without `--purge`, `wpctrl create staging` brings it back with its data.

## Security notes

- `wpctrl` needs root over ssh, or a user with passwordless sudo. Allow the login with a key
  only, no password logins (see [Root or sudo over ssh](#root-or-sudo-over-ssh)).
- The server only opens ssh, 80 and 443. Caddy uses TLS 1.3 only.
- The server never talks to GitHub. Releases are downloaded on your workstation, checked and
  then copied to the server.
- Downloads are checked against their SHA256 checksum. This protects against damaged downloads,
  not against someone who can publish into this repo: the releases are not signed yet.

## Other downloads in this repo

| Release | What it is |
| --- | --- |
| `wpctrl-vX.Y.Z` | `wpctrl` for macOS, Linux and Windows |
| `vX.Y.Z` | the Watchpost release package (`wpctrl deploy` fetches it for you) |
| `notifier-vX.Y.Z` | Watchpost Notifier for Windows (MSI or exe) and macOS |
| `hub-vX.Y.Z` | cluster hub package and `hubctl` (operator only) |
