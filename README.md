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
  need=()
  command -v curl >/dev/null || need+=(curl)
  [[ -s /etc/ssl/certs/ca-certificates.crt ]] || need+=(ca-certificates)
  if (( ${#need[@]} )); then
    read -r -p "Install ${need[*]} with APT? [y/N] " ok </dev/tty
    [[ $ok =~ ^([Yy]|[Yy][Ee][Ss])$ ]] || exit 2
    apt-get -o APT::Update::Error-Mode=any update
    apt-get install -y --no-remove --no-upgrade --no-install-recommends "${need[@]}"
  fi
  s=$(curl -fsSL https://raw.githubusercontent.com/TheMeti2004/TunnelManager-Installer/main/install.sh)
  bash -c "$s"
)
```

</details>

When prompted, enter your GitHub token to access the private release.
The installer hides your input and does not save the token.

Run `sudo tm` to open Tunnel Manager.

## Update

```bash
sudo tm update
```

You can also choose **Update → GitHub** in the menu.
For offline updates, choose **Update → Local file**.

<details>
<summary>Requirements and GitHub access</summary>

Use a fine-grained token with **Contents: Read-only** access to
`TheMeti2004/TunnelManager`. Enter it only at the hidden prompt.

The short command needs Bash 4.4+, curl and CA certificates. The installer
checks for Python 3.9+ at
`/usr/bin/python3`, iproute2, iputils-ping, procps, util-linux, coreutils,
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
d3c1d54c7710ca81c84364d3871bd26d99f36cd574c3eab68f4d60fd92446d8e
```

</details>
