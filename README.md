# Tunnel Manager Installer

Install or upgrade Tunnel Manager on Linux amd64. The application is a
private GitHub release. This repository contains the bootstrap only.

## Official install command

Use Bash as root on a trusted machine. Check that Bash, curl, CA certificates,
Python 3.9+ at /usr/bin/python3, iproute2, iputils-ping, procps, util-linux,
coreutils, gzip, tar, diffutils, openssl and iptables or nftables are present.
This script does not install OS packages.

```bash
(s=$(curl -fsSL https://raw.githubusercontent.com/TheMeti2004/TunnelManager-Installer/main/install.sh) && bash -c "$s")
```

This command runs the latest installer from `main` only after curl succeeds.
It trusts the current contents of `main`. The installer verifies the SHA-256
of the private release package. The command itself does not verify the installer.

Installer SHA-256 for this revision (manual verification only)
`2f8b0a32256c571b233147374ed0a230f2009877f531c6c0639e5868cb1e5758`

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
