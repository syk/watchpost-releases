# Watchpost setup: instructions for AI agents

You are an AI agent (e.g. Claude Code, Codex, OpenCode) and your user asked you to install
Watchpost on their server with `wpctrl`. Follow these steps in order. The human-readable
documentation is [README.md](README.md); read it if something here is unclear.

`wpctrl` runs on the user's workstation (the machine you run on) and does all work on the server
over the system `ssh`. Each Watchpost installation is an **environment** (e.g. `prod`), with its
own domain, database and admin user, behind Caddy with a Let's Encrypt certificate.

## Rules

- Ask before anything that changes the server. Show what you will run and wait for an explicit
  yes. Earlier yeses don't carry over to the next change.
- `wpctrl` needs a terminal to confirm. Your shell has none, so it stops with "needs a terminal
  to confirm, or --yes". Pass `--yes` **only** after the user approved that exact command.
- Never run `wpctrl delete`, `wpctrl delete --purge` or `wpctrl restore` unless the user asked
  for exactly that.
- Never edit `/opt/watchpost/compose.yaml` or `/opt/watchpost/Caddyfile` on the server.
  `wpctrl` rewrites them on every deploy.
- Never read, print or copy `/opt/watchpost/.env` or `/data/.secret_key`. They hold the admin
  passwords and the encryption key.
- The admin password is printed once during setup. Give it to the user in your reply, once.
  Never write it to a file, a note, your memory or a commit, and never repeat it later.
- `wpctrl` logs in as `root`, or as a user with passwordless sudo (wpctrl 1.8.0 and newer).
  Never create users, change sudoers or give a user sudo rights yourself; that's the user's job.
  Don't edit `wpctrl`'s remote scripts to work around anything.
- Don't pipe downloads into a shell without reading them first.
- `create` and `deploy` take several minutes. Use a command timeout of at least 15 minutes.

## 1. Collect the details

Ask the user for these, in one message:

| What | Example | Notes |
| --- | --- | --- |
| environment name | `prod` | `a-z`, `0-9`, `-`, starts with a letter, max. 20 characters |
| server | `203.0.113.10` | IP, host name or an alias from `~/.ssh/config` |
| ssh user | `root` or `deploy` | root, or a user with passwordless sudo (NOPASSWD); an ssh alias can set it |
| domain | `watchpost.example.com` | its DNS A record must point at the server |
| memory cap | `512m` | default: `512m` for `prod`, else `256m`; at least `192m` |

The server needs Ubuntu or Debian (with `apt-get`) and at least 512 MB RAM for one environment.
Caddy needs another 128 MB on top of all memory caps.

## 2. Check DNS

```sh
dig +short A watchpost.example.com
```

It needs to return the server's IP. If it doesn't, tell the user to set or fix the A record and
wait until it does. Without it, Caddy can't get a certificate.

## 3. Install wpctrl

If `wpctrl version` already works, skip to step 4 (run `wpctrl update` if the user agrees).

**macOS or Linux:** download the install script, read it, then run it.

```sh
curl -fsSL https://raw.githubusercontent.com/syk/watchpost-releases/main/install.sh -o /tmp/wpctrl-install.sh
cat /tmp/wpctrl-install.sh
sh /tmp/wpctrl-install.sh
```

It checks the download against the release's `SHA256SUMS` and installs to `~/.local/bin` (no
root needed). If it says `~/.local/bin` is not in `PATH`, call it as `~/.local/bin/wpctrl` for
now and tell the user which line to add to their shell profile.

**Windows:** download `wpctrl-windows-amd64.exe` and `SHA256SUMS` from the newest `wpctrl-v...`
release on https://github.com/syk/watchpost-releases/releases, compare the SHA256 hash
(`Get-FileHash`), rename the file to `wpctrl.exe` and put it into a folder in `PATH`.

Check:

```sh
wpctrl version
```

With a sudo user, it needs to be 1.8.0 or newer. Older versions only work as root; run
`wpctrl update` (after the user agrees).

## 4. Check the ssh login with a key

The examples from here on use `root@203.0.113.10`. For a sudo user, use e.g.
`deploy@203.0.113.10` and the "sudo" variants.

```sh
ssh -o BatchMode=yes -o ConnectTimeout=15 root@203.0.113.10 true            # root
ssh -o BatchMode=yes -o ConnectTimeout=15 deploy@203.0.113.10 sudo -n true  # sudo
```

`BatchMode=yes` makes ssh fail instead of asking for a password, and `sudo -n` does the same for
sudo. If it fails, stop. You can't type passwords and shouldn't. Tell the user to set up key
login (and for a sudo user, passwordless sudo) themselves, as in the README section "Root or
sudo over ssh", and to come back when it works. If the key has a passphrase, the user needs to
load it into the ssh agent first.

## 5. Turn off password logins on the server

Check what sshd allows right now:

```sh
ssh root@203.0.113.10 "sshd -T | grep -Ei '^(permitrootlogin|passwordauthentication|kbdinteractiveauthentication) '"
ssh deploy@203.0.113.10 "sudo -n sshd -T | grep -Ei '^(permitrootlogin|passwordauthentication|kbdinteractiveauthentication) '"
```

If it shows `prohibit-password` (or `without-password`) or `no` for root login, and `no` and
`no` for the other two, skip to step 6.

Otherwise, tell the user that password logins are still possible and ask whether you may switch
them off. Explain that this only blocks password logins, and that step 4 proved their key works.
With a sudo user, also offer `PermitRootLogin no` (no root login over ssh at all) instead of
`prohibit-password`, and let them choose. If they say no, note it in your final summary and go
on with step 6.

If they say yes (replace `prohibit-password` with `no` if they chose that):

```sh
# root
ssh root@203.0.113.10 "printf '%s\n' 'PermitRootLogin prohibit-password' 'PasswordAuthentication no' 'KbdInteractiveAuthentication no' > /etc/ssh/sshd_config.d/10-key-only.conf && sshd -t && systemctl reload ssh"
# sudo
ssh deploy@203.0.113.10 "printf '%s\n' 'PermitRootLogin no' 'PasswordAuthentication no' 'KbdInteractiveAuthentication no' | sudo -n tee /etc/ssh/sshd_config.d/10-key-only.conf >/dev/null && sudo -n sshd -t && sudo -n systemctl reload ssh"
```

- The `10-` prefix matters: sshd takes the first value it reads, and some cloud images ship a
  `50-cloud-init.conf` with `PasswordAuthentication yes`.
- If `sshd -t` reports an error, remove the file again
  (`rm /etc/ssh/sshd_config.d/10-key-only.conf`, with `sudo -n` for a sudo user), don't
  reload, and tell the user.
- If `systemctl reload ssh` fails because the unit is called `sshd`, use `systemctl reload sshd`.

Then open a **new** connection and check both, the login and the settings:

```sh
ssh -o BatchMode=yes root@203.0.113.10 "sshd -T | grep -Ei '^(permitrootlogin|passwordauthentication|kbdinteractiveauthentication) '"
ssh -o BatchMode=yes deploy@203.0.113.10 "sudo -n sshd -T | grep -Ei '^(permitrootlogin|passwordauthentication|kbdinteractiveauthentication) '"
```

If the new connection fails, tell the user right away. They may need the provider's web console
to undo it.

## 6. Create the environment

Show the user a summary and the exact command, and wait for an explicit yes:

```
Environment  prod
URL          https://watchpost.example.com
Server       root@203.0.113.10
Memory       512m
Changes      installs swap (2 GB), Docker, ufw (opens ssh, 80, 443) and Caddy where missing,
             creates the admin user and deploys the newest Watchpost release
```

```sh
wpctrl create prod --server 203.0.113.10 --user root --domain watchpost.example.com --memory 512m --deploy --yes
```

For a sudo user, pass it as `--user` (e.g. `--user deploy`). For an ssh alias, pass the alias as
`--server` and leave out `--user`.

`wpctrl` saves the configuration to `~/.config/wpctrl/wpctrl.yaml`. If the environment name
already exists there, it stops; ask the user what they want instead of editing the file.

The output contains a block "New admin logins, shown only now". Give that password to the user
as described in the rules, and tell them to log in and change it.

## 7. Verify

```sh
wpctrl status
curl -fsS https://watchpost.example.com/api/health
```

`wpctrl status` needs to show the environment as running, and the health check needs to
answer. If the certificate isn't there yet, wait a minute and try again (DNS or Let's Encrypt
can be slow). If it still fails, show the user the error output.

## 8. Final summary for the user

Tell the user, short:

- the URL, and that they need to log in with the admin password and change it
- whether password logins over ssh are off (step 5), or still on because they said no, and
  whether root can still log in over ssh
- that backups stay on the server and they should copy them off regularly:
  `wpctrl backup all --fetch`
- that the encryption key `/data/.secret_key` (in the environment's volume) is not part of
  fetched backups and needs its own safe copy
- the commands for later: `wpctrl` (menu), `wpctrl deploy prod` (update), `wpctrl status`

## Other tasks

If the user asks for something else later (deploy, backup, restore, a second environment), use
`wpctrl help <command>` and the README. The same rules apply: show the command, get a yes, then
run it with `--yes`.
