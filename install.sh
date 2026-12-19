#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Standalone check used by get.sh and embedded in the public installer.
set +x
set -euo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

tm_need_tool() {
  if ! type -P "$1" >/dev/null; then
    missing+=("$2")
  fi
}

tm_check_system() {
  missing=()
  if [[ ! -x /usr/bin/python3 ]] ||
     ! /usr/bin/python3 -I -B -S -c 'import sys,ssl,termios,fcntl,http.client,tarfile,hashlib,subprocess; sys.exit(sys.version_info < (3, 9))' 2>/dev/null; then
    missing+=(python3)
  fi
  tm_need_tool curl curl
  if [[ ! -s /etc/ssl/certs/ca-certificates.crt && ! -s /etc/pki/tls/certs/ca-bundle.crt ]]; then
    missing+=(ca-certificates)
  fi
  if ! type -P ip >/dev/null || ! type -P ss >/dev/null; then
    missing+=(iproute2)
  fi
  tm_need_tool ping iputils-ping
  tm_need_tool sysctl procps
  tm_need_tool flock util-linux
  tm_need_tool gzip gzip
  tm_need_tool cmp diffutils
  tm_need_tool tar tar
  tm_need_tool sha256sum coreutils
  tm_need_tool sed sed
  tm_need_tool grep grep
  tm_need_tool awk mawk
  tm_need_tool openssl openssl
  if ! type -P iptables >/dev/null && ! type -P nft >/dev/null; then
    missing+=(iptables)
  fi
}

tm_list_packages() {
  local line='' package
  for package in "$@"; do
    if (( ${#line} + ${#package} > 34 )); then
      printf '    %s\n' "$line" >&2
      line=''
    fi
    line+=${line:+ }$package
  done
  printf '    %s\n' "$line" >&2
}

# This bootstrap runs before lib/common.sh or Python is available. Mirror
# tm_setup_extra_input, including partial lines returned by a timed-out read.
tm_apt_extra_input() {
  local extra='' seen=1
  [[ -t 3 ]] || return 1
  while IFS= read -r -t 0.06 -n 4096 extra <&3; do
    seen=0
    extra=''
  done
  [[ -z "$extra" ]] || seen=0
  return "$seen"
}

tm_confirm_packages() {
  local reply
  printf '  Missing packages\n' >&2
  tm_list_packages "$@"
  printf '\n  APT will refresh package lists\n  and include required dependencies.\n' >&2
  if ! { exec 3<>/dev/tty; } 2>/dev/null; then
    printf '  Open an interactive terminal\n  to approve installation.\n' >&2
    return 2
  fi
  while tm_apt_extra_input; do
    printf '  Earlier input ignored.\n' >&2
  done
  printf '  Install missing packages? [y/N] ' >&3
  if ! IFS= read -r reply <&3; then
    reply=''
    printf '\n' >&3
  elif tm_apt_extra_input; then
    reply=''
    printf '  Multiple lines received.\n' >&2
  elif [[ ! -t 3 ]]; then
    printf '\n' >&3
  fi
  exec 3>&-
  case "$reply" in
    y|Y|[Yy][Ee][Ss]) return 0 ;;
    *) printf '  Cancelled. No packages changed.\n' >&2; return 2 ;;
  esac
}

tm_prepare_system() {
  local -a missing=()
  local ID=''
  if (( EUID != 0 )); then
    printf '  Run as root.\n' >&2
    return 1
  fi
  if [[ "$OSTYPE" != linux* || "$HOSTTYPE" != x86_64 ]] || (( BASH_VERSINFO[0] < 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] < 4) )); then
    printf '  Requires Linux x86-64 and Bash 4.4 or newer.\n' >&2
    return 1
  fi
  if [[ -L /var/lib/tunnel-manager/rollback.journal || -s /var/lib/tunnel-manager/rollback.journal ||
        -e /var/lib/tunnel-manager/rollback.journal.pending || -L /var/lib/tunnel-manager/rollback.journal.pending ]]; then
    printf '  Recovery pending. Check tm status\n  and tm rollback before updating.\n' >&2
    return 1
  fi
  tm_check_system
  (( ${#missing[@]} )) || return 0
  if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091
    . /etc/os-release
  fi
  if [[ ( "$ID" != ubuntu && "$ID" != debian ) || ! -x /usr/bin/apt-get ]]; then
    printf '  Install these packages manually\n' >&2
    tm_list_packages "${missing[@]}"
    return 1
  fi
  tm_confirm_packages "${missing[@]}" || return $?
  if ! /usr/bin/apt-get -o APT::Update::Error-Mode=any update </dev/null; then
    printf '  Could not refresh APT.\n  Check repository access and retry.\n' >&2
    return 1
  fi
  if ! DEBIAN_FRONTEND=noninteractive /usr/bin/apt-get install -y --no-remove --no-upgrade \
      --no-install-recommends "${missing[@]}" </dev/null; then
    printf '  Package installation failed.\n  Check APT and retry.\n' >&2
    return 1
  fi
  hash -r
  tm_check_system
  if (( ${#missing[@]} )); then
    printf '  Still missing or incompatible\n' >&2
    tm_list_packages "${missing[@]}"
    printf '  Check package versions (Python 3.9+).\n' >&2
    return 1
  fi
}

tm_validate_args() {
  local pin='' value
  while (( $# )); do
    case "$1" in
      -h|--help)
        printf 'Usage: bash install.sh [--yes] [--sha256 HASH]\n'
        printf 'Package installation always requires interactive approval.\n'
        exit 0 ;;
      --yes) ;;
      --sha256|--sha256=*)
        if [[ "$1" == --sha256 ]]; then
          shift
          value=${1:-}
        else
          value=${1#*=}
        fi
        if [[ -n "$pin" || ! "$value" =~ ^[a-fA-F0-9]{64}$ ]]; then
          printf '  Provide one 64-digit SHA-256 hash.\n' >&2
          return 2
        fi
        pin=$value ;;
      *)
        printf '  Unknown option. See --help.\n' >&2
        return 2 ;;
    esac
    shift
  done
}

tm_validate_args "$@"
tm_prepare_system
exec /usr/bin/python3 -I -B -S - "$@" <<'TM_RELEASE_PY'
# SPDX-License-Identifier: MIT
"""Shared GitHub release client. Also embedded verbatim in the public installer."""
import argparse
import contextlib
import fcntl
import hashlib
import http.client
import io
import json
import os
import platform
import re
import resource
import select
import shutil
import signal
import ssl
import stat
import subprocess
import sys
import tarfile
import tempfile
import termios
import textwrap
import time
from pathlib import Path
from urllib.parse import urlsplit

REPO = 'TheMeti2004/TunnelManager'
API = 'api.github.com'
BASE = '/repos/' + REPO + '/releases/'
CDN = {'release-assets.githubusercontent.com', 'objects.githubusercontent.com',
       'github-releases.githubusercontent.com'}
VERSION = r'(?:0|[1-9][0-9]{0,7})\.(?:0|[1-9][0-9]{0,7})\.(?:0|[1-9][0-9]{0,7})'
MAX_PACKAGE = 128 * 1024 * 1024
MAX_CONTENT = 384 * 1024 * 1024
SAFE_ENV = {'PATH': '/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin',
            'LC_ALL': 'C', 'HOME': '/root'}
UNIT = Path('/etc/systemd/system/tunnel-manager-apply.service')
STATE = Path('/var/lib/tunnel-manager')
MENU_COLOR = False
CONFIRM_YES = ('y', 'yes')


class Failure(Exception):
    pass


class Unauthorized(Failure):
    pass


class Retry(Exception):
    pass


def require(condition, message):
    if not condition:
        raise Failure(message)


def menu_output():
    # Match tm_menu_color_on before clearing the environment. This process
    # owns the menu session, including child progress and final diagnostics.
    global MENU_COLOR
    color = os.environ.get('TM_MENU_COLOR')
    MENU_COLOR = color in ('1', 'yes', 'on') or (
        color not in ('0', 'no', 'off') and not os.environ.get('NO_COLOR')
        and (os.environ.get('TERM') or 'dumb') != 'dumb' and os.isatty(2))
    try:
        fd = os.open('/dev/tty', os.O_WRONLY | os.O_NOCTTY)
        try:
            # Keep the actual stdout fd on the tty so terminal size and
            # isatty() also work when the caller redirected tm's stdout.
            os.dup2(fd, 1)
            os.dup2(fd, 2)
        finally:
            if fd not in (1, 2):
                os.close(fd)
    except OSError:
        raise Failure('Open an interactive terminal to continue.') from None


def show(message, indent=2, *, dim=0):
    columns = max(30, min(88, shutil.get_terminal_size((80, 24)).columns) - 2 - indent)
    for line in textwrap.wrap(message, width=columns, replace_whitespace=False) or ['']:
        if MENU_COLOR and dim:
            line = '\033[2m' + line[:dim] + '\033[0m' + line[dim:]
        print(' ' * indent + line, flush=True)


def hint(message):
    show(message, dim=len(message))


def row(label, value):
    if len(value) + 16 >= shutil.get_terminal_size((80, 24)).columns:
        hint(label)
        show(value, indent=4)
    else:
        show(f'{label:<12}  {value}', dim=12)


def confirmation_extra_input(fd, mode):
    # Canonical reads hide an unfinished second line. Expose queued bytes
    # without flushing them, then use the same quiet period as tm_setup_extra_input.
    probe = mode.copy()
    probe[3] &= ~(termios.ICANON | termios.ECHO | termios.ECHONL)
    probe[6] = mode[6].copy()
    probe[6][termios.VMIN] = 1
    probe[6][termios.VTIME] = 0
    try:
        termios.tcsetattr(fd, termios.TCSANOW, probe)
        return bool(select.select([fd], [], [], 0.06)[0])
    finally:
        termios.tcsetattr(fd, termios.TCSAFLUSH, mode)


def ask(prompt, secret=False, menu=False):
    # Never fall back to visible stdin. A shell here-document may be on fd 0.
    try:
        fd = os.open('/dev/tty', os.O_RDWR | os.O_NOCTTY)
    except OSError:
        raise Failure('Open an interactive terminal to continue.') from None
    try:
        mode = termios.tcgetattr(fd)
        try:
            if secret:
                hidden = mode.copy()
                hidden[3] &= ~(termios.ECHO | termios.ECHONL)
                termios.tcsetattr(fd, termios.TCSAFLUSH, hidden)
            else:
                # Discard pasted answers and keystrokes queued during the request.
                termios.tcflush(fd, termios.TCIFLUSH)
            os.write(fd, ('  ' + prompt + ' ').encode())
            value = os.read(fd, 4096)
        finally:
            if secret:
                termios.tcsetattr(fd, termios.TCSAFLUSH, mode)
                os.write(fd, b'\n')
        if not value.endswith(b'\n'):
            if not secret:
                os.write(fd, b'\n')
            raise SystemExit(2)
        answer = value.decode('utf-8', 'replace').strip()
        # Drain every answer, including Back/Cancel, before returning to the shell.
        if not secret and (confirmation_extra_input(fd, mode) or b'\n' in value[:-1]):
            show('Multiple lines received. Nothing confirmed.')
            raise SystemExit(2)
        if answer.lower() == 'q':
            raise SystemExit(5 if menu else 2)
        if answer.lower() == 'back' or (secret and not answer):
            raise SystemExit(2)
        return answer
    finally:
        os.close(fd)


def confirm(prompt, menu=False):
    if len(prompt) + 11 >= shutil.get_terminal_size((80, 24)).columns:
        show(prompt)
        prompt = 'Continue?'
    while True:
        answer = ask(prompt + ' [y/N]', menu=menu).lower()
        if answer in CONFIRM_YES:
            return
        if answer in ('', 'n', 'no'):
            raise SystemExit(2)
        hint('Enter y or n.')


def redirect(location):
    try:
        u = urlsplit(location)
        if (u.scheme == 'https' and u.netloc in CDN and u.path.startswith('/')
                and not u.fragment and not re.search(r'[\x00-\x20\\\x7f]', location)):
            return u.netloc, u.path + ('?' + u.query if u.query else '')
    except ValueError:
        pass
    raise Failure('Untrusted download redirect.')


def request(path, token, output, limit, binary=False, progress=False):
    """Only GitHub's API receives Authorization. Never print headers/URLs."""
    require(path == BASE + 'latest' or re.fullmatch(re.escape(BASE) + r'assets/[1-9][0-9]*', path),
            'Unexpected release endpoint.')
    if not re.fullmatch(r'[A-Za-z0-9._-]{8,512}', token):
        raise Unauthorized('Invalid token format.')
    deadline = time.monotonic() + (300 if progress else 70)
    for attempt in range(3):
        output.seek(0)
        output.truncate()
        dest, target = API, path
        last = -1
        try:
            for hop in range(2):
                headers = {'User-Agent': 'TunnelManager-Installer',
                           'Accept': 'application/octet-stream' if binary else 'application/vnd.github+json'}
                if dest == API:
                    headers['Authorization'] = 'Bearer ' + token
                with contextlib.closing(http.client.HTTPSConnection(dest, timeout=20,
                                      context=ssl.create_default_context())) as conn:
                    conn.request('GET', target, headers=headers)
                    resp = conn.getresponse()
                    status = resp.status
                    if status in (301, 302, 303, 307, 308):
                        require(binary and not hop, 'Unexpected redirect.')
                        dest, target = redirect(resp.getheader('Location', ''))
                        continue
                    if status == 401:
                        require(dest == API, 'Download link rejected. Restart the installer.')
                        raise Unauthorized('Invalid or expired token.')
                    if status == 404:
                        raise Failure('Repository or release unavailable. Check access.')
                    if status == 429 or (status == 403 and (resp.getheader('Retry-After')
                                                          or resp.getheader('X-RateLimit-Remaining') == '0')):
                        raise Failure('GitHub rate limit reached. Try again later.')
                    require(status != 403, 'Access denied. Check repository permissions.')
                    if status in (408, 500, 502, 503, 504) and not resp.getheader('Retry-After'):
                        raise Retry()
                    require(status == 200, 'Download failed (HTTP %d).' % status)
                    length = resp.getheader('Content-Length')
                    if length is not None:
                        require(re.fullmatch(r'[0-9]{1,12}', length) and 0 < int(length) <= limit,
                                'Unexpected file size.')
                    total = 0
                    while True:
                        require(time.monotonic() < deadline, 'Download timed out.')
                        data = resp.read(min(limit - total + 1, 65536))
                        if not data:
                            break
                        total += len(data)
                        require(total <= limit, 'Download exceeds size limit.')
                        output.write(data)
                        percent = 100 * total // limit
                        if progress and sys.stdout.isatty() and percent != last:
                            print('\r  Downloading      %3d%%' % percent, end='', flush=True)
                            last = percent
                    if (length is not None and total != int(length)) or (binary and total != limit):
                        raise Retry()
                    return
        except ssl.SSLError:
            raise Failure('TLS validation or connection failed.') from None
        except (Retry, http.client.HTTPException, TimeoutError, ConnectionError, OSError) as exc:
            if isinstance(exc, OSError) and exc.errno in (13, 28, 30, 122):
                raise Failure('Cannot write the download. Check space and permissions.') from None
            if attempt == 2 or time.monotonic() >= deadline:
                raise Failure('Incomplete download or connection failure.') from None
        finally:
            if last >= 0:
                print(flush=True)
        show('Retrying download (%d/3)...' % (attempt + 2))
        time.sleep(1 << attempt)
    raise Failure('Download failed.')


def unique(pairs):
    data = {}
    for k, v in pairs:
        require(k not in data, 'Duplicate release field.')
        data[k] = v
    return data


def parse_json(raw):
    try:
        result = json.loads(raw, object_pairs_hook=unique)
    except (ValueError, RecursionError):
        raise Failure('Invalid release metadata.') from None
    require(type(result) is dict, 'Invalid release metadata.')
    return result


def semver(v):
    require(isinstance(v, str) and re.fullmatch(VERSION, v), 'Unsupported release version.')
    return tuple(map(int, v.split('.')))


def filename(version):
    return 'tunnel-manager-%s-linux-amd64-offline.tar.gz' % version


def assets(info):
    tag = info.get('tag_name')
    require(isinstance(tag, str) and tag.startswith('v') and info.get('draft') is False
            and info.get('prerelease') is False, 'No stable release available.')
    version = tag[1:]
    semver(version)
    names = {filename(version): MAX_PACKAGE, 'SHA256SUMS': 4096, 'release.json': 16384}
    found = {}
    require(isinstance(info.get('assets'), list), 'Missing release asset list.')
    for entry in info['assets']:
        require(isinstance(entry, dict) and isinstance(entry.get('name'), str),
                'Invalid release asset.')
        n = entry['name']
        if n not in names:
            continue
        require(n not in found and entry.get('state') == 'uploaded'
                and type(entry.get('id')) is int and entry['id'] > 0
                and type(entry.get('size')) is int and 0 < entry['size'] <= names[n],
                'Invalid or duplicate release asset.')
        found[n] = entry
    require(found.keys() == names.keys(), 'Release files missing for Linux amd64.')
    return version, found


def fetch(entry, token, out, progress=False):
    request(BASE + 'assets/' + str(entry['id']), token, out, entry['size'], True, progress)
    require(out.tell() == entry['size'], 'Incomplete download.')
    out.seek(0)
    h = hashlib.sha256()
    for chunk in iter(lambda: out.read(65536), b''):
        h.update(chunk)
    digest = h.hexdigest()
    if entry.get('digest') is not None:
        require('sha256:' + digest == entry['digest'], 'GitHub asset checksum mismatch.')
    return digest


def download(directory, token, current, yes, public, pin, menu=False):
    raw = io.BytesIO()
    show('Checking GitHub release...')
    request(BASE + 'latest', token, raw, 2 * 1024 * 1024)
    version, entries = assets(parse_json(raw.getvalue()))
    row('Installed', current or 'None')
    row('Available', version)
    if current and semver(current) > semver(version):
        raise Failure('Installed version is newer. Downgrade blocked.')
    if current == version:
        show('Already up to date.')
        if not public:
            return
        confirm('Reinstall this version?')
    elif menu:
        row('Source', 'GitHub stable')
        row('SHA-256', 'Check before install')
        row('Backup', 'If settings exist')
        row('Boot service', 'No restart')
        hint('Enter or back returns. q cancels.')
        confirm('Update?', menu=True)
    elif not yes:
        confirm('Update?' if current else 'Install?')
    name = filename(version)
    show('Checking release files...')
    small = {}
    for n in ('SHA256SUMS', 'release.json'):
        buf = io.BytesIO()
        fetch(entries[n], token, buf)
        small[n] = buf.getvalue()
    manifest = parse_json(small['release.json'])
    match = re.fullmatch(rb'([a-f0-9]{64})  ' + re.escape(name.encode()) + rb'\n?', small['SHA256SUMS'])
    require(match and manifest.get('version') == version and manifest.get('file') == name
            and manifest.get('platform') == 'linux/amd64'
            and manifest.get('size') == entries[name]['size']
            and manifest.get('sha256') == match[1].decode(), 'Inconsistent release metadata.')
    digest = manifest['sha256']
    require(not pin or pin.lower() == digest, 'Trusted checksum mismatch.')
    require(shutil.disk_usage(directory).free >= 4 * entries[name]['size'] + 32 * 1024 * 1024,
            'Insufficient space for download.')
    # A rejected credential can be retried in the same private directory.
    # Only clean up files actually created by this attempt.
    package = directory / name
    out = package.open('x+b')
    try:
        with out:
            actual = fetch(entries[name], token, out, True)
        require(actual == digest, 'Release checksum mismatch.')
    except BaseException:
        package.unlink(missing_ok=True)
        raise
    (directory / 'verified').write_text(version + ' ' + digest, encoding='ascii')


def interrupt(signum, frame):
    # Ctrl-C can reach both processes. The parent's follow-up SIGTERM must
    # not interrupt the child's finally block while it restores terminal echo.
    signal.pthread_sigmask(signal.SIG_BLOCK, (signal.SIGINT, signal.SIGTERM, signal.SIGHUP))
    raise KeyboardInterrupt


def retrieve(directory, current, yes, public, pin, menu=False):
    # The installer never inherits a token, redirect URL or authenticated connection.
    sys.stdout.flush()
    pid = os.fork()
    if pid == 0:
        result = 1
        try:
            hint('Private: ' + REPO)
            hint('Token needs Contents: Read-only.')
            hint('Enter or back returns. q cancels.' if menu else 'Press Enter to cancel.')
            for attempt in range(3):
                try:
                    token = ask('GitHub token (hidden):', secret=True, menu=menu)
                    download(directory, token, current, yes, public, pin, menu=menu)
                    result = 0
                    break
                except Unauthorized as e:
                    show(str(e))
                    if attempt < 2:
                        hint('Attempts left   %d' % (2 - attempt))
                finally:
                    token = None
        except KeyboardInterrupt:
            result = 130
        except SystemExit as e:
            result = e.code if e.code in (2, 5) else 1
        except Failure as e:
            show(str(e))
        except BaseException:
            show('Cannot read the release or terminal. Check access and free space.')
        finally:
            os._exit(result)
    try:
        _, status = os.waitpid(pid, 0)
    except KeyboardInterrupt:
        with contextlib.suppress(ProcessLookupError):
            os.kill(pid, signal.SIGTERM)
        with contextlib.suppress(ChildProcessError):
            os.waitpid(pid, 0)
        raise
    code = os.waitstatus_to_exitcode(status)
    if code == 130 or code < 0:
        raise KeyboardInterrupt
    if code:
        raise SystemExit(code)


def inspect_package(package, version, digest, tree=None):
    # Independently check all archived names and hashes before executing install.sh.
    h = hashlib.sha256()
    with package.open('rb') as stream:
        for data in iter(lambda: stream.read(65536), b''):
            h.update(data)
    require(h.hexdigest() == digest, 'Package changed after download.')
    prefix = 'tunnel-manager-' + version + '/'
    hashes, listing, total = {}, {}, 0
    needed = {'bin/tm', 'bin/tunnel-manager', 'install.sh', 'uninstall.sh',
              'lib/common.sh', 'lib/load.sh', 'lib/github.py',
              'systemd/tunnel-manager-apply.service.in'}
    with tarfile.open(package, mode='r:gz') as tar:
        for item in tar:
            name = item.name[len(prefix):]
            require(item.isfile() and item.name.startswith(prefix) and not item.issparse()
                    and len(name) <= 200 and '..' not in name and name not in hashes
                    and re.fullmatch(r'(?:[A-Za-z0-9_][A-Za-z0-9_.-]*/)*[A-Za-z0-9_][A-Za-z0-9_.-]*', name)
                    and 0 <= item.size <= MAX_PACKAGE and len(hashes) < 512,
                    'Unsafe or duplicate archive entry.')
            total += item.size
            require(total <= MAX_CONTENT, 'Unpacked package too large.')
            sha = hashlib.sha256()
            with contextlib.ExitStack() as ctx:
                stream = ctx.enter_context(tar.extractfile(item))
                target = None
                if tree:
                    (tree / name).parent.mkdir(mode=0o700, parents=True, exist_ok=True)
                    target = ctx.enter_context((tree / name).open('xb'))
                if name in ('FILES.sha256', 'lib/common.sh'):
                    require(item.size < 262144, 'Invalid file list or version source.')
                    data = stream.read()
                    if name == 'FILES.sha256':
                        for line in data.decode('ascii').splitlines():
                            value, path = line.split('  ', 1)
                            require(path not in listing, 'Duplicate manifest entry.')
                            listing[path] = value
                    else:
                        require(re.findall(rb'^TM_VERSION="([^"]+)"$', data, re.M) == [version.encode()],
                                'Version in package does not match release.')
                    stream.seek(0)
                for data in iter(lambda: stream.read(65536), b''):
                    sha.update(data)
                    if target:
                        target.write(data)
            hashes[name] = sha.hexdigest()
    require(hashes.pop('FILES.sha256', None) and needed.issubset(hashes) and hashes == listing,
            'Package files do not match the manifest.')


def run(cmd, env=SAFE_ENV, capture=False, compact=False):
    result = subprocess.run(cmd, env=env, stdout=subprocess.PIPE if capture or compact else None,
                            stderr=subprocess.STDOUT if compact else None, check=False)
    if compact:
        # The inner offline installer and tm update both print a success banner.
        # Report one result after checking the installed version. Keep diagnostics.
        for line in result.stdout.decode(errors='replace').splitlines():
            if not result.returncode and (re.match(r'^\S+Z INFO ', line) or line.startswith((
                    'Installed Tunnel Manager into ', 'Open the menu with: ',
                    'No firewall rules, tunnels, or routes were changed.'))):
                continue
            show(line)
    if result.returncode:
        raise Failure('Operation failed. Check the messages above.')
    return result.stdout.decode().strip() if capture else ''


def ensure_prerequisites():
    mapping = {'ip': 'iproute2', 'ss': 'iproute2', 'ping': 'iputils-ping', 'sysctl': 'procps',
               'flock': 'util-linux', 'gzip': 'gzip', 'cmp': 'diffutils', 'tar': 'tar',
               'sha256sum': 'coreutils', 'openssl': 'openssl'}
    missing = {pkg for tool, pkg in mapping.items() if not shutil.which(tool)}
    if not (shutil.which('iptables') or shutil.which('nft')):
        missing.add('iptables')
    if not missing:
        return
    raise Failure('Install the missing system packages first: ' + ', '.join(sorted(missing)))


def check_location(path, directory=False):
    require(path.is_absolute() and path.resolve() == path and not path.is_symlink()
            and (not path.exists() or (path.is_dir() if directory else path.is_file())),
            'Unexpected file or linked install path.')


def check_install_paths(prefix):
    lib = prefix / 'lib/tunnel-manager'
    # bin/tunnel-manager would otherwise prefer a source checkout's lib/load.sh.
    require(not (prefix / 'lib/load.sh').is_file(), 'Conflicting library: ' + str(prefix / 'lib/load.sh'))
    for path in (prefix, prefix / 'bin', prefix / 'lib', prefix / 'share', lib,
                 prefix / 'share/tunnel-manager'):
        check_location(path, True)
        if path.exists():
            info = path.stat()
            require(info.st_uid == 0 and not info.st_mode & 0o022,
                    'Unsafe install directory: ' + str(path))


def get_current(prefix):
    lib = prefix / 'lib/tunnel-manager'
    tm = prefix / 'bin/tm'
    check_install_paths(prefix)
    targets = [tm, prefix / 'bin/tunnel-manager', lib / 'common.sh', lib / 'load.sh']
    for path in targets:
        check_location(path)
    if not any(p.exists() for p in targets):
        return None
    for path in lib.glob('*.sh'):
        check_location(path)
        targets.append(path)
    require(all(p.is_file() for p in targets) and os.access(tm, os.X_OK)
            and all(p.stat().st_uid == 0 and not p.stat().st_mode & 0o022 for p in targets),
            'Incomplete or untrusted installation. Check saved files before retrying.')
    v = run([str(tm), '--dry-run', 'version'], capture=True)
    semver(v)
    return v


def install_targets(prefix):
    return (prefix / 'bin/tm', prefix / 'bin/tunnel-manager',
            prefix / 'lib/tunnel-manager', prefix / 'share/tunnel-manager', UNIT)


def clean_partial(prefix, pending):
    require(pending.read_bytes() == b'initial-install-v1\n', 'Unrecognized installation record.')
    for path in install_targets(prefix):
        check_location(path, path in (prefix / 'lib/tunnel-manager', prefix / 'share/tunnel-manager'))
    saved = None
    for path in install_targets(prefix):
        if path.exists():
            if not saved:
                saved = Path(tempfile.mkdtemp(dir=STATE, prefix='partial-'))
                show('Interrupted installation saved in ' + str(saved))
            dest = saved / path.relative_to('/')
            dest.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
            shutil.move(str(path), str(dest))
    if Path('/run/systemd/system').is_dir():
        run(['systemctl', 'daemon-reload'])
    pending.unlink()


def check_empty_destinations(prefix):
    for path in install_targets(prefix):
        require(not path.exists() and path.resolve() == path and not path.is_symlink(),
                'Destination in use: ' + str(path) + '. Existing files kept.')


def install_first(tree, version, prefix, pending):
    check_empty_destinations(prefix)
    with pending.open('xb') as out:
        out.write(b'initial-install-v1\n')
        out.flush()
        os.fsync(out.fileno())
    try:
        show('Installing Tunnel Manager...')
        cmd = ['/bin/bash', str(tree / 'install.sh'), '--prefix', str(prefix), '--skip-packages']
        if not Path('/run/systemd/system').is_dir():
            cmd.append('--skip-systemd')
            show('No active systemd. Skipping boot service.')
        run(cmd, compact=True)
        require(get_current(prefix) == version, 'Installed version check failed.')
        pending.unlink()
    except BaseException:
        show('Installation failed. Moving new files aside.')
        clean_partial(prefix, pending)
        raise
    show('Installed       ' + version)
    show('Run tm to open the menu.')


def perform(prefix, public, yes, pin, menu=False, reviewed=None):
    pending = STATE / 'initial-install.pending'
    check_location(pending)
    journal = STATE / 'rollback.journal'
    checkpoint = STATE / 'rollback.journal.pending'
    require(not checkpoint.is_symlink() and not checkpoint.exists() and not journal.is_symlink()
            and (not journal.exists() or (journal.is_file() and journal.stat().st_size == 0)),
            'Recovery pending. Check tm status and tm rollback before updating.')
    recovering = False
    if pending.exists():
        require(public and prefix == Path('/usr/local'), 'Restart the public installer to recover.')
        require(pending.read_bytes() == b'initial-install-v1\n', 'Unrecognized installation record.')
        check_install_paths(prefix)
        lib = prefix / 'lib/tunnel-manager'
        for path in install_targets(prefix):
            check_location(path, path in (lib, prefix / 'share/tunnel-manager'))
        if all(p.is_file() for p in (prefix / 'bin/tm', prefix / 'bin/tunnel-manager',
                                     lib / 'common.sh', lib / 'load.sh', lib / 'uninstall.sh')):
            # A crash after copying the files might leave only the marker.
            # A working installation must never be treated as disposable.
            current = get_current(prefix)
            show('Found installation ' + current + '.')
            confirm('Keep it and clear the recovery flag?')
            pending.unlink()
        else:
            confirm('Save incomplete files and retry installation?')
            partial = {p: p.lstat() for p in install_targets(prefix) if p.exists()}
            recovering, current = True, None
    else:
        current = get_current(prefix)
        if public and current is None:
            check_empty_destinations(prefix)
    require(public or current, 'No existing installation found.')
    if public:
        ensure_prerequisites()
    with tempfile.TemporaryDirectory(prefix='tm-release-', dir=STATE) as temp:
        directory = Path(temp)
        retrieve(directory, current, yes, public, pin, menu=menu)
        if not (directory / 'verified').is_file():
            return False
        version, digest = (directory / 'verified').read_text('ascii').split()
        semver(version)
        package = directory / filename(version)
        tree = directory / 'src'
        show('Verifying package...')
        try:
            inspect_package(package, version, digest, None if current else tree)
        except (tarfile.TarError, EOFError, ValueError):
            raise Failure('Invalid release archive or file list.') from None
        if menu:
            row('Verification', 'OK')
        else:
            show('Verification    OK')
        if recovering:
            check_install_paths(prefix)
            require(partial == {p: p.lstat() for p in install_targets(prefix) if p.exists()},
                    'Installation files changed. Check saved files before retrying.')
            clean_partial(prefix, pending)
        require(get_current(prefix) == current, 'Installed version changed. Try again.')
        if current:
            # The 1.0.0 local update path also validates this digest after copying.
            tm = str(prefix / 'bin/tm')
            env = dict(SAFE_ENV, TM_UPDATE_ARCHIVE=str(package), TM_EXPECTED_VERSION=current)
            # Pre-release builds can have the same version but an older updater.
            backend = prefix / 'lib/tunnel-manager/update.sh'
            if (semver(current) >= (1, 0, 4) and backend.is_file() and not backend.is_symlink()
                    and b'TM_BACKUP_UNDER_LOCK' in backend.read_bytes()):
                env['TM_BACKUP_UNDER_LOCK'] = '1'
                for key in ('TM_REVIEWED_SETTINGS', 'TM_REVIEWED_INSTALL'):
                    value = (reviewed or {}).get(key, '')
                    if re.fullmatch('[a-f0-9]{64}', value):
                        env[key] = value
            else:
                conf = Path('/etc/tunnel-manager')
                if (conf / 'host.conf').exists() or any(conf.glob('*/*.conf')):
                    name = 'pre-update-%s-%s.tar.gz' % (current, directory.name[11:])
                    show('Backing up settings...')
                    run([tm, 'backup', 'create', '--output', str(STATE / 'backups' / name), '--yes'])
            show('Reinstalling...' if current == version else 'Updating...')
            run([tm, 'update', '--sha256', digest, '--yes'], env, compact=True)
            require(get_current(prefix) == version, 'Installed version check failed.')
            if menu:
                row('Updated to', version)
            else:
                show(('Reinstalled     ' if current == version else 'Updated to      ') + version)
        else:
            install_first(tree, version, prefix, pending)
        return True


def main():
    parser = argparse.ArgumentParser(description='Tunnel Manager GitHub release installer',
                                     allow_abbrev=False)
    parser.add_argument('--update', metavar='PREFIX')
    parser.add_argument('--menu', action='store_true', help=argparse.SUPPRESS)
    parser.add_argument('--yes', action='store_true')
    parser.add_argument('--sha256', default='')
    args = parser.parse_args()
    require(not args.menu or args.update, '--menu requires --update.')
    if args.menu:
        menu_output()
    os.umask(0o077)
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
    reviewed = {key: os.environ.get(key, '') for key in ('TM_REVIEWED_SETTINGS', 'TM_REVIEWED_INSTALL')}
    os.environ.clear()
    os.environ.update(SAFE_ENV)
    require(sys.version_info >= (3, 9), 'Python 3.9 or newer required.')
    require(os.geteuid() == 0, 'Run as root.')
    require(sys.platform == 'linux' and platform.machine() in ('x86_64', 'amd64'),
            'Requires Linux amd64.')
    require(not args.sha256 or re.fullmatch('[a-fA-F0-9]{64}', args.sha256), 'Invalid SHA-256.')
    prefix = Path(args.update or '/usr/local')
    require(prefix.is_absolute() and prefix not in (Path('/'), Path('/etc')), 'Invalid prefix.')
    if not args.menu:
        show('Tunnel Manager')
        show('GitHub update' if args.update else 'Installation')
        show('')
    check_location(STATE, True)
    STATE.mkdir(mode=0o700, parents=True, exist_ok=True)
    require(STATE.stat().st_uid == 0 and not STATE.stat().st_mode & 0o022,
            'Unsafe installer state directory.')
    # The directory FD survives atomic file swaps. Process exit releases this lock.
    lock = os.open(STATE, os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise Failure('Another installation is in progress.') from None
        try:
            installed = perform(prefix, not args.update, args.yes, args.sha256, menu=args.menu, reviewed=reviewed)
        except SystemExit as error:
            if error.code == 2 and not args.menu:
                show('Cancelled.')
            raise
        if args.menu and installed:
            raise SystemExit(10)
    finally:
        os.close(lock)


if __name__ == '__main__':
    try:
        for sig in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
            signal.signal(sig, interrupt)
        main()
    except KeyboardInterrupt:
        show('Interrupted. Check installation status before retrying.')
        sys.exit(130)
    except Failure as error:
        show(str(error))
        sys.exit(1)
    except Exception:
        show('Cannot finish installation. Check system tools, permissions and free space.')
        sys.exit(1)
TM_RELEASE_PY
