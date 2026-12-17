# Tunnel Manager Installer

Install or upgrade Tunnel Manager on Linux amd64. The application is a
private GitHub release. This repository contains the bootstrap only.

## Install

Use a root shell on a trusted machine. Check that Bash, curl, CA certificates,
Python 3.9+ at /usr/bin/python3, iproute2, iputils-ping, procps, util-linux,
coreutils, gzip, tar, diffutils, openssl and iptables or nftables are present.
This script does not install OS packages.

```bash
(set -eu; f=$(mktemp); trap 'rm -f -- "$f"' EXIT; curl -fsS --proto '=https' --max-time 60 -o "$f" https://raw.githubusercontent.com/TheMeti2004/TunnelManager-Installer/main/install.sh; echo "2f8b0a32256c571b233147374ed0a230f2009877f531c6c0639e5868cb1e5758  $f" | sha256sum -c -; bash "$f")
```

The pinned command stops if main changes. Obtain a new trusted command
when the installer is updated. Verify the script before running as root.

Paste a fine-grained GitHub token at the hidden prompt. Grant only
**Contents: Read-only** on **TheMeti2004/TunnelManager**. Enter cancels.
Do not put credentials in a command, file, URL or chat. Use a private,
unrecorded terminal. No GitHub login or saved token is required.

## Update

For 1.0.0 run the same install command once. Starting with 1.0.1 use
`sudo tm update` or **Update → GitHub**. Each operation prompts again.
Use **Local file** to upgrade from a trusted offline package.

Only the GitHub API receives the token. Release assets and their SHA-256
checksums come from GitHub. This trusts the GitHub account. It provides
no independent publisher signature. To pin a separate trusted archive hash,
pass `--sha256 HASH` to the installer or updater.
