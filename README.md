# Tunnel Manager Installer

Install and update Tunnel Manager on Linux (x86-64).

## Official install command

Run this command in Bash as root.

```bash
(s=$(curl -fsSL https://raw.githubusercontent.com/TheMeti2004/TunnelManager-Installer/main/install.sh) && bash -c "$s")
```

On Ubuntu and Debian, the installer lists missing packages and asks before
using APT. Press Enter to cancel. If everything is ready, it skips APT.

<details>
<summary>Minimal server without curl or CA certificates</summary>

Paste this entire block into Bash as root on Ubuntu or Debian. It asks
before installing any missing download tools, then runs the same installer.
You may see a second prompt for the remaining prerequisites.

```bash
(
  set -e
  (( EUID == 0 )) || { echo 'Run as root.'; exit 1; }
  [[ $OSTYPE == linux* && $HOSTTYPE == x86_64 ]] && (( BASH_VERSINFO[0] * 100 + BASH_VERSINFO[1] >= 404 )) || { echo 'Requires Linux x86-64 and Bash 4.4+.'; exit 1; }
  [[ ! -s /var/lib/tunnel-manager/rollback.journal && ! -L /var/lib/tunnel-manager/rollback.journal &&
     ! -e /var/lib/tunnel-manager/rollback.journal.pending && ! -L /var/lib/tunnel-manager/rollback.journal.pending ]] || { echo 'Recovery pending. Check tm status.'; exit 1; }
  need=()
  type -P curl >/dev/null || need+=(curl)
  [[ -s /etc/ssl/certs/ca-certificates.crt ]] || need+=(ca-certificates)
  if (( ${#need[@]} )); then
    [[ -r /etc/os-release ]] && . /etc/os-release
    [[ ${ID:-} == ubuntu || ${ID:-} == debian ]] && [[ -x /usr/bin/apt-get ]] || { echo 'Requires Ubuntu or Debian with APT.'; exit 1; }
    tm_apt_extra_input() {
      local extra='' seen=1
      [[ -t 3 ]] || return 1
      while IFS= read -r -t 0.06 -n 4096 extra <&3; do seen=0; extra=''; done
      [[ -z "$extra" ]] || seen=0
      return "$seen"
    }
    printf '  Missing packages\n    %s\n' "${need[*]}" >&2
    { exec 3<>/dev/tty; } 2>/dev/null || { echo 'Interactive terminal required.'; exit 2; }
    while tm_apt_extra_input; do echo '  Earlier input ignored.' >&2; done
    IFS= read -r -p "  Install with APT? [y/N] " ok <&3 || { echo 'Cancelled.'; exit 2; }
    if tm_apt_extra_input; then echo '  Multiple lines received. Cancelled.' >&2; exit 2; fi
    exec 3>&-
    [[ $ok =~ ^([Yy]|[Yy][Ee][Ss])$ ]] || { echo 'Cancelled.'; exit 2; }
    apt-get -o APT::Update::Error-Mode=any update
    apt-get install -y --no-remove --no-upgrade --no-install-recommends "${need[@]}"
  fi
  s=$(curl -fsSL https://raw.githubusercontent.com/TheMeti2004/TunnelManager-Installer/main/install.sh)
  bash -c "$s"
)
```

</details>

Enter your GitHub token at the hidden prompt. The installer does not save it.
Check the version, then type `y` to install. Press Enter to cancel.
Packages already installed by APT will remain installed.

Run `tm` as root or `sudo tm` to open the menu. Running the command again
offers an update or asks before reinstalling the same version.

## Update

```bash
sudo tm update
```

You can also choose **Update → GitHub** in the menu.
For offline updates, choose **Update → Local file**.

<details>
<summary>Requirements and GitHub access</summary>

Use an interactive terminal and a fine-grained token with **Contents: Read-only**
access to `TheMeti2004/TunnelManager`. Enter it only at the hidden prompt.
If the release is unavailable, check that the account and token both have access.

The short command needs Bash 4.4+, curl and CA certificates. The installer
checks for Python 3.9+ at `/usr/bin/python3`, iproute2, iputils-ping, procps, util-linux, coreutils,
gzip, tar, diffutils, sed, grep, awk, OpenSSL and either iptables or nftables.
The release comes from GitHub. APT uses your configured OS repositories.
Package approval is separate from `--yes`.

If your current version lacks the GitHub update option, run the install command once.

</details>

<details>
<summary>Verify the download</summary>

The command runs the latest installer from `main` after a successful download.
It does not verify the script itself. The installer checks the release package
against the SHA-256 checksum published on GitHub.

**Installer SHA-256**

```text
367d8dd718060783b83454e45e869bbeb53ebdc6443bbe1f574055787d9a18e9
```

</details>
