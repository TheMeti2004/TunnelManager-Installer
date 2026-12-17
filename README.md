# Tunnel Manager Installer

Install and update Tunnel Manager on Linux (x86-64).

## Official install command

Run this command in Bash as root.

```bash
(s=$(curl -fsSL https://raw.githubusercontent.com/TheMeti2004/TunnelManager-Installer/main/install.sh) && bash -c "$s")
```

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

The installer requires Bash, curl, CA certificates, Python 3.9+ at
`/usr/bin/python3`, iproute2, iputils-ping, procps, util-linux, coreutils,
gzip, tar, diffutils, OpenSSL and either iptables or nftables.

If your current version lacks the GitHub update option, run the install command once.

</details>

<details>
<summary>Verify the download</summary>

The command runs the latest installer from `main` after a successful download.
It does not verify the script itself. The installer checks the release package
against the SHA-256 checksum published on GitHub.

**Installer SHA-256**

```text
2f8b0a32256c571b233147374ed0a230f2009877f531c6c0639e5868cb1e5758
```

</details>
