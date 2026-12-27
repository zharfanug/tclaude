#!/usr/bin/env bash
# tclaude v1.5.0 - https://github.com/zharfanug/tclaude
# SPDX-License-Identifier: GPL-3.0-or-later

TOOL_NAME=tclaude
TOOL_REPO=zharfanug/tclaude
TOOL_VERSION=1.5.0

# Logging and colors.

# Copy log lines to LOG_FILE when LOG_TO_FILE=true (units of the old diskmon
# set both). No default file: a fixed name in /tmp could be a planted link.
LOG_FILE=${LOG_FILE:-}
LOG_TO_FILE=${LOG_TO_FILE:-false}

# shellcheck disable=SC2034
if [ -t 2 ]; then
  ESC=$(printf '\033')
  R="${ESC}[1;31m"
  G="${ESC}[1;32m"
  Y="${ESC}[1;33m"
  B="${ESC}[1;34m"
  DIM="${ESC}[2m"
  C0="${ESC}[0m"
else
  R='' G='' Y='' B='' DIM='' C0=''
fi

log_format() {
  _zn_level=$1
  shift
  _zn_ts=$(date '+%Y-%m-%d %H:%M:%S %z')
  _zn_msg="$_zn_ts - $_zn_level : $*"

  case $_zn_level in
    WARN)  printf '%s\n' "$_zn_ts - ${Y}WARN${C0} : $*" >&2 ;;
    ERROR) printf '%s\n' "$_zn_ts - ${R}ERROR${C0} : $*" >&2 ;;
    *)     printf '%s\n' "$_zn_msg" ;;
  esac

  if [ "$LOG_TO_FILE" = "true" ] && [ -n "$LOG_FILE" ]; then
    printf '%s\n' "$_zn_msg" >>"$LOG_FILE"
  fi
}

log()       { log_format INFO "$@"; }
log_warn()  { log_format WARN "$@"; }
log_error() { log_format ERROR "$@"; }

die() {
  log_error "$@"
  exit 1
}

# Dependency guards.

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "Required command not found: $1"
}

require_cmd_list() {
  for _zn_cmd do
    require_cmd "$_zn_cmd"
  done
}

is_root() {
  [ "$(id -u)" -eq 0 ]
}

# Downloading release assets and verifying checksums.

# Where release assets come from. ZN_DL_BASE may point to a URL or to a local
# directory holding the same files (offline install).
zn_asset_base() {
  printf '%s\n' "${ZN_DL_BASE:-https://github.com/${TOOL_REPO}/releases/latest/download}"
}

# download URL OUTPUT: curl, falling back to wget. Returns non-zero on failure.
download() {
  _zn_url=$1
  _zn_out=$2

  if command -v curl >/dev/null 2>&1; then
    curl -fsSL --connect-timeout 5 --max-time 60 -o "$_zn_out" "$_zn_url"
  elif command -v wget >/dev/null 2>&1; then
    wget -qO "$_zn_out" --timeout=10 --tries=1 "$_zn_url"
  else
    log_error "Neither curl nor wget is available, please install one of them"
    return 1
  fi
}

# fetch_asset NAME OUTPUT: get one release asset from zn_asset_base.
fetch_asset() {
  _zn_base=$(zn_asset_base)
  if [ -d "$_zn_base" ]; then
    cp "$_zn_base/$1" "$2" 2>/dev/null
  else
    download "$_zn_base/$1" "$2"
  fi
}

# sha256_of FILE: prints the hash, or nothing if no sha256 tool exists.
sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  elif command -v sha256 >/dev/null 2>&1; then
    sha256 -q "$1"
  fi
}

# verify_sha256 FILE HASH_FILE: 0 = verified or skipped (with warning),
# 1 = mismatch.
verify_sha256() {
  _zn_expected=$(awk '{print $1; exit}' "$2" 2>/dev/null)
  if [ -z "$_zn_expected" ]; then
    log_warn "Checksum file is empty, checksum NOT verified"
    return 0
  fi

  _zn_actual=$(sha256_of "$1")
  if [ -z "$_zn_actual" ]; then
    log_warn "No sha256 tool found (sha256sum/shasum/sha256), checksum NOT verified"
    return 0
  fi

  if [ "$_zn_expected" != "$_zn_actual" ]; then
    log_error "Checksum mismatch for ${1##*/} (expected $_zn_expected, got $_zn_actual)"
    return 1
  fi

  log "Checksum verified"
}

# Installing a tool: /opt/<tool> as root, ~/.local/<tool> otherwise.

zn_default_prefix() {
  if is_root; then
    printf '%s\n' "/opt/$TOOL_NAME"
  else
    printf '%s\n' "$HOME/.local/$TOOL_NAME"
  fi
}

# bash build if bash exists, POSIX sh build otherwise.
zn_variant() {
  if command -v bash >/dev/null 2>&1; then
    printf 'bash\n'
  else
    printf 'sh\n'
  fi
}

# zn_realdir DIR: physical path (symlinks and trailing slashes resolved),
# empty if DIR doesn't exist.
zn_realdir() {
  (cd "$1" 2>/dev/null && pwd -P)
}

# zn_path_hint BIN_DIR: warn only when typing the tool's name would NOT run
# the copy in BIN_DIR: either BIN_DIR isn't in PATH, or another copy of the
# tool comes earlier in PATH.
zn_path_hint() {
  _zn_bin=$1
  _zn_want=$(zn_realdir "$_zn_bin")
  _zn_first=
  _zn_first_dir=
  _zn_in_path=

  _zn_old_ifs=$IFS
  IFS=:
  set -f
  for _zn_d in $PATH; do
    [ -n "$_zn_d" ] || continue
    _zn_real=$(zn_realdir "$_zn_d")
    [ -n "$_zn_real" ] || continue
    if [ -z "$_zn_first" ] && [ -f "$_zn_d/$TOOL_NAME" ] && [ -x "$_zn_d/$TOOL_NAME" ]; then
      _zn_first=$_zn_d/$TOOL_NAME
      _zn_first_dir=$_zn_real
    fi
    [ "$_zn_real" = "$_zn_want" ] && _zn_in_path=1
  done
  set +f
  IFS=$_zn_old_ifs

  if [ -n "$_zn_in_path" ]; then
    [ "$_zn_first_dir" = "$_zn_want" ] && return 0
    log_warn "$_zn_first comes earlier in your PATH, so '$TOOL_NAME' runs that copy, not $_zn_bin/$TOOL_NAME"
    log_warn "Move $_zn_bin before $(dirname "$_zn_first") in PATH, or remove the other copy"
    return 0
  fi

  if [ -f "$HOME/.bashrc" ]; then
    # shellcheck disable=SC2088
    _zn_rc="~/.bashrc"
  else
    # shellcheck disable=SC2088
    _zn_rc="~/.profile"
  fi

  log_warn "$_zn_bin is not in your PATH. Add it with:"
  # shellcheck disable=SC2016
  printf '\n  echo '\''export PATH="%s:$PATH"'\'' >> %s\n\n' "$_zn_bin" "$_zn_rc" >&2
  log_warn "Then open a new shell. Install as root to get a /usr/local/bin/$TOOL_NAME link for all users instead."
  if [ -n "$_zn_first" ]; then
    log_warn "Until then, '$TOOL_NAME' runs $_zn_first"
  fi
}

# zn_install_files [PREFIX]: download, verify and swap in the latest release,
# and (as root) link it. The part of an install an old copy runs during -U,
# so keep it small and stable. Everything else belongs in zn_post_update.
zn_install_files() {
  _zn_prefix=${1:-$(zn_default_prefix)}
  _zn_variant=$(zn_variant)
  _zn_asset="$TOOL_NAME.$_zn_variant"
  _zn_bin_dir="$_zn_prefix/bin"
  _zn_target="$_zn_bin_dir/$TOOL_NAME"

  _zn_tmp=$(mktemp -d 2>/dev/null) || die "Could not create a temporary directory"
  # shellcheck disable=SC2064
  trap "rm -rf '$_zn_tmp'" EXIT INT TERM

  log "Downloading $_zn_asset from $(zn_asset_base)"
  fetch_asset "$_zn_asset" "$_zn_tmp/$_zn_asset" || die "Failed to download $_zn_asset"

  if fetch_asset "$_zn_asset.sha256" "$_zn_tmp/$_zn_asset.sha256"; then
    verify_sha256 "$_zn_tmp/$_zn_asset" "$_zn_tmp/$_zn_asset.sha256" || die "Aborting install, nothing was changed"
  else
    log_warn "Could not get $_zn_asset.sha256, checksum NOT verified"
  fi

  mkdir -p "$_zn_bin_dir" || die "Could not create $_zn_bin_dir"
  if is_root; then
    # Explicit modes: a hardened umask (e.g. 027) would otherwise leave
    # these 750 and block other users from running the tool.
    chmod 755 "$_zn_prefix" "$_zn_bin_dir" || die "Could not set permissions on $_zn_prefix"
  fi

  # Copy beside the target, then rename: replaces atomically, even while
  # the old copy is running (self-update).
  cp "$_zn_tmp/$_zn_asset" "$_zn_target.new" || die "Could not write to $_zn_bin_dir"
  chmod 755 "$_zn_target.new"
  mv -f "$_zn_target.new" "$_zn_target" || die "Could not install $_zn_target"
  log "Installed $_zn_target ($_zn_variant build)"

  if is_root; then
    ln -sf "$_zn_target" "/usr/local/bin/$TOOL_NAME" || die "Could not link /usr/local/bin/$TOOL_NAME"
    log "Linked /usr/local/bin/$TOOL_NAME"
  fi

  rm -rf "$_zn_tmp"
  trap - EXIT INT TERM
}

# zn_install: fresh install from install.sh (always the newest code). The
# installed copy then runs its own setup (tool_post_install), if it has any.
zn_install() {
  zn_install_files
  _zn_bin="$(zn_default_prefix)/bin/$TOOL_NAME"
  "$_zn_bin" --post-install || die "Setup failed, fix the problem and run: $_zn_bin --post-install"
  is_root || zn_path_hint "$(zn_default_prefix)/bin"
}

# Self-update (-U).

# zn_ver_gt A B: true if version A is newer than B (X.Y.Z, optional "v").
zn_ver_gt() {
  awk -v a="${1#v}" -v b="${2#v}" 'BEGIN {
    na = split(a, x, "."); nb = split(b, y, ".")
    n = na > nb ? na : nb
    for (i = 1; i <= n; i++) {
      if (x[i] + 0 > y[i] + 0) exit 0
      if (x[i] + 0 < y[i] + 0) exit 1
    }
    exit 1
  }'
}

zn_latest_version() {
  _zn_vf=$(mktemp 2>/dev/null) || return 1
  if fetch_asset VERSION "$_zn_vf"; then
    tr -d ' \r\n' <"$_zn_vf"
    rm -f "$_zn_vf"
  else
    rm -f "$_zn_vf"
    return 1
  fi
}

zn_self_update() {
  _zn_self=$(readlink -f "$0" 2>/dev/null) || _zn_self=$0
  _zn_prefix=${_zn_self%/bin/*}

  if [ "$_zn_self" != "$_zn_prefix/bin/$TOOL_NAME" ]; then
    die "$_zn_self is not an installed copy, use the install script instead"
  fi

  if [ ! -w "$_zn_prefix/bin" ]; then
    case $_zn_prefix in
      /opt/*) die "No write access to $_zn_prefix/bin, run as root: sudo $TOOL_NAME -U" ;;
      *) die "No write access to $_zn_prefix/bin, run -U as the user who installed it" ;;
    esac
  fi

  _zn_latest=$(zn_latest_version) || die "Could not get the latest version"
  case $_zn_latest in
    ''|*[!0-9.]*|.*|*.|*..*) die "Got an invalid latest version ('$(printf '%.40s' "$_zn_latest")'), check your network or proxy" ;;
  esac

  if ! zn_ver_gt "$_zn_latest" "$TOOL_VERSION"; then
    log "$TOOL_NAME v$TOOL_VERSION is up to date"
    return 0
  fi

  log "Updating $TOOL_NAME v$TOOL_VERSION -> v$_zn_latest"
  zn_install_files "$_zn_prefix"

  _zn_new="$_zn_prefix/bin/$TOOL_NAME"
  _zn_now=$("$_zn_new" -v 2>/dev/null)
  if [ "$_zn_now" != "$TOOL_NAME v$_zn_latest" ]; then
    die "Update finished but the installed copy reports '${_zn_now:-nothing}', expected v$_zn_latest"
  fi

  # Hand over: the rest of the update runs in the NEW version's code.
  exec "$_zn_new" --post-update "$TOOL_VERSION"
}

# zn_post_update OLD_VERSION: runs in the new copy right after -U swapped it
# in. Tools can define tool_post_update OLD_VERSION for config migrations,
# service restarts, cleanup.
zn_post_update() {
  _zn_old=$1
  [ -n "$_zn_old" ] || die "--post-update needs the previous version"

  _zn_self=$(readlink -f "$0" 2>/dev/null) || _zn_self=$0
  _zn_prefix=${_zn_self%/bin/*}

  if command -v tool_post_update >/dev/null 2>&1; then
    tool_post_update "$_zn_old" \
      || die "Post-update step failed, fix the problem and run: $TOOL_NAME --post-update $_zn_old"
  fi

  is_root || zn_path_hint "$_zn_prefix/bin"
  log "Updated to v$TOOL_VERSION"
}

# zn_post_install: runs in the installed copy right after install.sh put it
# in place. Tools can define tool_post_install for setup (settings files,
# hooks outside $PREFIX).
zn_post_install() {
  if command -v tool_post_install >/dev/null 2>&1; then
    tool_post_install
  fi
}

# Options every tool shares. Each tool defines show_help and calls
# zn_common_opt "$@" before parsing its own arguments.

zn_help_common() {
  cat <<EOF
  -U            Update to the latest release
  -v, --version Show version
  -h, --help    Show this help
EOF
}

zn_common_opt() {
  case $1 in
    -h|--help)
      show_help
      exit 0
      ;;
    -v|--version)
      printf '%s v%s\n' "$TOOL_NAME" "$TOOL_VERSION"
      exit 0
      ;;
    -U)
      zn_self_update
      exit $?
      ;;
    --post-install)
      # Internal, not in help: run by install.sh after installing.
      zn_post_install
      exit $?
      ;;
    --post-update)
      # Internal, not in help: run by the previous version after -U.
      zn_post_update "$2"
      exit $?
      ;;
  esac
}

# Shell side of tools with a Python part (lib/py/*.py + data/<tool>/py/*.py,
# embedded by ./build as the function zn_py_exec, which execs python3 on it).

# zn_require_python: python3 >= 3.7 or die with how to install it.
zn_require_python() {
  if command -v python3 >/dev/null 2>&1; then
    python3 -c 'import sys; sys.exit(sys.version_info < (3, 7))' 2>/dev/null && return 0
    die "$TOOL_NAME needs Python 3.7 or newer, found $(python3 -V 2>&1)"
  fi
  if command -v apt-get >/dev/null 2>&1; then _zn_hint="apt-get install python3"
  elif command -v apk >/dev/null 2>&1; then _zn_hint="apk add python3"
  elif command -v dnf >/dev/null 2>&1; then _zn_hint="dnf install python3"
  elif command -v yum >/dev/null 2>&1; then _zn_hint="yum install python3"
  elif command -v zypper >/dev/null 2>&1; then _zn_hint="zypper install python3"
  elif command -v pacman >/dev/null 2>&1; then _zn_hint="pacman -S python"
  else _zn_hint="your package manager"
  fi
  die "$TOOL_NAME needs python3 (3.7 or newer). Install it with: $_zn_hint"
}

# The Python part, run as: python3 - ARGS (script on stdin).
# -I: ignore PYTHON* variables, user site-packages and the current folder.
zn_py_exec() {
  exec python3 -I -u - "$@" <<'ZN_PY_EOF'
# tclaude v1.5.0 - https://github.com/zharfanug/tclaude
# SPDX-License-Identifier: GPL-3.0-or-later

import base64
import calendar
import errno
import fcntl
import glob
import http.client
import json
import os
import re
import shlex
import shutil
import signal
import socket
import stat
import struct
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request


# Shared Python (standard library only, Python 3.7+): logging, state files,
# stop signals. Concatenated with the other lib/py/*.py files and the tool's
# own data/<tool>/py/*.py into one script, embedded in the shell builds.

# Strings never to print (tokens). Every log line is scrubbed.
ZN_SECRETS = []

def zn_log(level, msg):
    msg = str(msg)
    for s in ZN_SECRETS:
        if s:
            msg = msg.replace(s, '***')
    ts = time.strftime('%Y-%m-%d %H:%M:%S %z')
    out = sys.stdout if level == 'INFO' else sys.stderr
    out.write('%s - %s : %s\n' % (ts, level, msg))
    out.flush()

def log(msg):
    zn_log('INFO', msg)

def log_warn(msg):
    zn_log('WARN', msg)

def log_error(msg):
    zn_log('ERROR', msg)

class ZnFatal(Exception):
    """A problem the user must fix: printed without a traceback, exit 1."""

def zn_read_json(path):
    try:
        with open(path, 'r', encoding='utf-8') as fh:
            return json.load(fh)
    except FileNotFoundError:
        return None
    except (OSError, ValueError) as exc:
        log_warn('Ignoring unreadable state file %s: %s' % (path, exc))
        return None

def zn_write_json(path, obj):
    """Replace path atomically (write beside it, fsync, rename), mode 600."""
    tmp = '%s.tmp' % path
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    try:
        with os.fdopen(fd, 'w', encoding='utf-8') as fh:
            json.dump(obj, fh, separators=(',', ':'))
            fh.flush()
            os.fsync(fh.fileno())
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise
    os.rename(tmp, path)

def zn_lock(path):
    """Hold an exclusive lock on path for the life of the process, or None
    if another process holds it."""
    fd = os.open(path, os.O_WRONLY | os.O_CREAT, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError as exc:
        os.close(fd)
        if exc.errno in (errno.EAGAIN, errno.EACCES, errno.EWOULDBLOCK):
            return None
        raise
    return fd

class ZnStop:
    """Set by SIGTERM, SIGINT or SIGHUP; the main loop checks it."""

    def __init__(self):
        self.requested = False
        for sig in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
            signal.signal(sig, self._handle)

    def _handle(self, signum, frame):
        self.requested = True

    def sleep(self, seconds):
        """Sleep, waking early (within 0.2 s) when a stop is requested."""
        end = time.monotonic() + seconds
        while not self.requested:
            left = end - time.monotonic()
            if left <= 0:
                break
            time.sleep(min(left, 0.2))

def zn_interval(text):
    """'30', '30s', '5m', '2h', '1d' -> seconds. ValueError if invalid."""
    text = str(text).strip()
    units = {'s': 1, 'm': 60, 'h': 3600, 'd': 86400}
    mult = 1
    if text and text[-1] in units:
        mult = units[text[-1]]
        text = text[:-1]
    if not text or any(c not in '0123456789' for c in text):
        raise ValueError('invalid interval')
    return int(text) * mult


# Follow log files by name, reliably:
# - a file is tracked by identity (device + inode), not by path, so a rename
#   (rotation) is noticed: what is left in the old file is read to the end
#   before the new file at the same path is read from its start;
# - truncation or rewrite in place (copytruncate) is noticed by size and by
#   a fingerprint of the first bytes, and reading restarts from 0;
# - the glob pattern is re-checked on every poll; files that appear while
#   running are read from their start;
# - positions can be saved and resumed, including the rest of a file that
#   was rotated while the process was stopped.

ZN_HEAD = 64            # bytes fingerprinted at the start of each file
ZN_READ_BUDGET = 1 << 20  # max bytes read per file per poll
ZN_MAX_LINE = 1 << 16   # a longer "line" without newline is cut here

class _ZnFile:
    __slots__ = ('path', 'fd', 'dev', 'ino', 'pos', 'buf', 'head')

    def __init__(self, path, fd, dev, ino):
        self.path = path
        self.fd = fd
        self.dev = dev
        self.ino = ino
        self.pos = 0       # offset just past the last line handed out
        self.buf = b''     # bytes read after pos (an unfinished line)
        self.head = b''    # first bytes of the file, up to ZN_HEAD

class ZnTailer:
    def __init__(self, pattern, saved=None):
        """saved: what positions() returned in a previous run, or None for
        a first start (then existing files are followed from their end)."""
        self.pattern = pattern
        self.files = {}   # (dev, ino) -> _ZnFile
        self.more = False  # a read stopped at the budget: poll again soon
        self._resume = saved
        self._started = False

    # ---- public

    def poll(self):
        """Return new complete lines as a list of (path, bytes)."""
        self.more = False
        out = []
        found = self._glob()

        if not self._started:
            self._started = True
            out.extend(self._start(found))
        else:
            # Files gone from the pattern (rotated away or deleted): finish
            # them first, so their last lines come before the new file's.
            for key in [k for k in self.files if k not in found]:
                out.extend(self._finish(self.files.pop(key)))
            for key, (path, st) in found.items():
                f = self.files.get(key)
                if f is not None:
                    f.path = path  # renamed within the pattern
                    continue
                f = self._open(path, st, 0)
                if f is not None:
                    log('Following %s' % path)
                    self.files[key] = f

        for f in list(self.files.values()):
            out.extend(self._read(f))
        return out

    def positions(self):
        return {
            'time': time.time(),
            'files': [
                {'path': f.path, 'dev': f.dev, 'ino': f.ino, 'pos': f.pos,
                 'head': f.head.hex()}
                for f in self.files.values()
            ],
        }

    def close(self):
        for f in self.files.values():
            try:
                os.close(f.fd)
            except OSError:
                pass
        self.files = {}

    # ---- internals

    def _glob(self):
        found = {}
        for path in sorted(glob.glob(self.pattern)):
            try:
                st = os.stat(path)
            except OSError:
                continue
            if stat.S_ISREG(st.st_mode):
                found.setdefault((st.st_dev, st.st_ino), (path, st))
        return found

    def _start(self, found):
        """First poll: resume saved positions, or start at the end."""
        saved = self._resume
        self._resume = None
        out = []
        if saved is None:
            for key, (path, st) in found.items():
                f = self._open(path, st, st.st_size)
                if f is not None:
                    self.files[key] = f
            if self.files:
                log('Following %s (new lines only)' % ', '.join(
                    f.path for f in self.files.values()))
            return out

        since = saved.get('time') or 0
        by_key = {}
        for s in saved.get('files') or []:
            try:
                by_key[(int(s['dev']), int(s['ino']))] = s
            except (KeyError, TypeError, ValueError):
                continue

        # Saved files no longer under the pattern: rotated while stopped.
        # Read the rest of them first, if they can still be found.
        for key, s in by_key.items():
            if key in found:
                continue
            old = self._find_inode(s.get('path') or '', key)
            if old is None:
                log_warn('%s was rotated or removed while stopped; lines written '
                         'to it after the last run could not be read' % s.get('path'))
                continue
            path, st = old
            f = self._open(path, st, int(s.get('pos') or 0), s.get('head'))
            if f is not None:
                log('Reading the rest of %s (rotated while stopped)' % path)
                out.extend(self._finish(f))

        for key, (path, st) in found.items():
            s = by_key.get(key)
            if s is not None:
                start = int(s.get('pos') or 0)
                head = s.get('head')
            elif st.st_mtime >= since - 1:
                start, head = 0, None   # new, or written to, since last run
            else:
                start, head = st.st_size, None
            f = self._open(path, st, start, head)
            if f is not None:
                log('Following %s from byte %d' % (path, f.pos))
                self.files[key] = f
        return out

    def _find_inode(self, path, key):
        d = os.path.dirname(path) or '.'
        try:
            names = os.listdir(d)
        except OSError:
            return None
        for name in names:
            p = os.path.join(d, name)
            try:
                st = os.stat(p)
            except OSError:
                continue
            if (st.st_dev, st.st_ino) == key and stat.S_ISREG(st.st_mode):
                return p, st
        return None

    def _open(self, path, st, start, head_hex=None):
        try:
            fd = os.open(path, os.O_RDONLY)
        except OSError as exc:
            log_error('Cannot open %s: %s' % (path, exc))
            return None
        fst = os.fstat(fd)
        if (fst.st_dev, fst.st_ino) != (st.st_dev, st.st_ino):
            os.close(fd)   # replaced between stat and open: next poll
            return None
        f = _ZnFile(path, fd, fst.st_dev, fst.st_ino)
        if start > fst.st_size:
            start = 0      # truncated since the position was saved
        if head_hex is not None and start > 0:
            try:
                want = bytes.fromhex(head_hex)
            except ValueError:
                want = b''
            if os.pread(fd, len(want), 0) != want:
                start = 0  # different content at the same inode: rewritten
        f.pos = start
        os.lseek(fd, start, os.SEEK_SET)
        self._update_head(f)
        return f

    def _update_head(self, f):
        n = min(ZN_HEAD, f.pos + len(f.buf))
        if len(f.head) < n:
            f.head = os.pread(f.fd, n, 0)

    def _rewritten(self, f):
        try:
            size = os.fstat(f.fd).st_size
        except OSError:
            return False
        if size < f.pos + len(f.buf):
            return True
        return bool(f.head) and os.pread(f.fd, len(f.head), 0) != f.head

    def _read(self, f, final=False):
        out = []
        if self._rewritten(f):
            log_warn('%s was truncated or rewritten, reading it from the start' % f.path)
            f.pos, f.buf, f.head = 0, b'', b''
            os.lseek(f.fd, 0, os.SEEK_SET)
        got = 0
        while True:
            try:
                chunk = os.read(f.fd, 65536)
            except OSError as exc:
                log_error('Cannot read %s: %s' % (f.path, exc))
                break
            if not chunk:
                break
            f.buf += chunk
            got += len(chunk)
            if got >= ZN_READ_BUDGET and not final:
                self.more = True
                break
        if b'\n' in f.buf:
            parts = f.buf.split(b'\n')
            f.buf = parts.pop()
            for line in parts:
                f.pos += len(line) + 1
                out.append((f.path, line))
        while len(f.buf) > ZN_MAX_LINE:
            out.append((f.path, f.buf[:ZN_MAX_LINE]))
            f.buf = f.buf[ZN_MAX_LINE:]
            f.pos += ZN_MAX_LINE
        if final and f.buf:
            out.append((f.path, f.buf))
            f.pos += len(f.buf)
            f.buf = b''
        self._update_head(f)
        return out

    def _finish(self, f):
        """Read a file that is going away to its end, then close it."""
        out = self._read(f, final=True)
        try:
            os.close(f.fd)
        except OSError:
            pass
        return out


# Lines waiting to be delivered. Kept in memory; the tool saves items()
# together with the read positions in one state file, so after a crash or
# restart nothing read is lost (at worst a few lines are sent twice).

ZN_QUEUE_MAX_LINES = 20000
ZN_QUEUE_MAX_BYTES = 8 << 20

class ZnQueue:
    def __init__(self, saved=None):
        saved = saved or {}
        self.items = [str(x) for x in (saved.get('items') or [])]
        self.dropped = int(saved.get('dropped') or 0)
        self.size = sum(len(x) for x in self.items)
        # When the oldest waiting line arrived (for batching). Unknown after
        # a restart: treat as old, send soon.
        self.since = 0.0 if self.items else None

    def __len__(self):
        return len(self.items)

    def add(self, line):
        if self.since is None:
            self.since = time.monotonic()
        self.items.append(line)
        self.size += len(line)
        drop = 0
        while len(self.items) - drop > ZN_QUEUE_MAX_LINES or self.size > ZN_QUEUE_MAX_BYTES:
            self.size -= len(self.items[drop])
            drop += 1
            if drop >= len(self.items):
                break
        if drop:
            if not self.dropped:
                log_warn('Queue full (%d lines waiting), dropping the oldest lines'
                         % len(self.items))
            del self.items[:drop]
            self.dropped += drop

    def done(self, n, rest=None):
        """The first n items were delivered; rest replaces the next item
        (the undelivered part of a line split across messages)."""
        self.size -= sum(len(x) for x in self.items[:n])
        del self.items[:n]
        if rest is not None and self.items:
            self.size += len(rest) - len(self.items[0])
            self.items[0] = rest
        if not self.items:
            self.since = None

    def state(self):
        return {'items': self.items, 'dropped': self.dropped}


# HTTP with urllib (no third-party packages). Honors https_proxy etc.

def zn_post_form(url, fields, timeout=15):
    """POST form fields. Returns (status, parsed JSON or None, error text).
    status is None when no HTTP response came back at all."""
    data = urllib.parse.urlencode(fields).encode('utf-8')
    req = urllib.request.Request(url, data=data, method='POST')
    req.add_header('User-Agent', 'zn-tools')
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            status, body = resp.status, resp.read()
    except urllib.error.HTTPError as exc:
        status = exc.code
        try:
            body = exc.read()
        except (OSError, http.client.HTTPException):
            body = b''
    except urllib.error.URLError as exc:
        return None, None, str(exc.reason)
    except (OSError, socket.timeout, http.client.HTTPException, ValueError) as exc:
        return None, None, str(exc) or exc.__class__.__name__
    try:
        doc = json.loads(body.decode('utf-8', 'replace'))
    except ValueError:
        doc = None
    return status, doc, '' if doc is not None else body[:200].decode('utf-8', 'replace')

def zn_get(url, timeout=15, max_bytes=256 << 20, headers=None):
    """GET url. Returns (status, body bytes, error text); status is None
    when no HTTP response came back. A body over max_bytes is an error."""
    req = urllib.request.Request(url, method='GET')
    req.add_header('User-Agent', 'zn-tools')
    for k, v in (headers or {}).items():
        req.add_header(k, v)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            status, body = resp.status, resp.read(max_bytes + 1)
    except urllib.error.HTTPError as exc:
        try:
            body = exc.read(4096)
        except (OSError, http.client.HTTPException):
            body = b''
        return exc.code, body, 'HTTP %s' % exc.code
    except urllib.error.URLError as exc:
        return None, b'', str(exc.reason)
    except (OSError, socket.timeout, http.client.HTTPException, ValueError) as exc:
        return None, b'', str(exc) or exc.__class__.__name__
    if len(body) > max_bytes:
        return status, b'', 'response larger than %d bytes' % max_bytes
    return status, body, ''


# tclaude: Claude Code sessions in tmux with Remote Control, managed from
# the command line or a Telegram bot.
#
# Run by the shell part of tclaude (never by hand): python3 - CMD ARGS
#   add NAME [PATH] [-p PROFILE] [-- CLAUDE_ARGS...]
#   rm NAME | ls | status [NAME] | restore [NAME...] | save
#   restart [-f] NAME [-p PROFILE] | history [COUNT|all]
#   resume ID [-n NAME] [-p PROFILE] [-- CLAUDE_ARGS...]
#   run       the service: restore sessions, keep their records fresh, bot
#   check     getMe with the configured token: prints @username
#             (exit 2: token rejected, 1: no answer)
# Environment:
#   TCLAUDE_HOME        data folder (conf/tclaude.conf, state/), ~/.local/tclaude
#   TCLAUDE_API_URL     Telegram API base (tests), https://api.telegram.org
#   TCLAUDE_CLAUDE_DIR  Claude's folder (sessions/, projects/), ~/.claude
#   TCLAUDE_WAIT        overrides link_wait (tests)
#   TCLAUDE_BROWSER_PORT  DevTools port of the shared browser, 9333
#   TCLAUDE_BROWSER       browser to run (tests), else chromium / google-chrome-stable

NAME_RE = re.compile(r'^[A-Za-z0-9][A-Za-z0-9_-]{0,31}$')
URL_RE = re.compile(r'https://claude\.ai/code[^\s"\'<>)\]]*')
TRUST_RE = re.compile(r'trust (the files in )?this folder|one you trust', re.I)
TAG = '@tclaude'
CONF_KEYS = ('token', 'chat', 'users', 'base', 'claude_args',
             'interval', 'on_close', 'restore_at_boot', 'trust', 'link_wait', 'notify', 'model', 'effort',
             'permission_mode')
DEFAULT_ARGS = ''
# Advanced settings and their defaults.
ADVANCED = (('interval', '2m'), ('on_close', 'forget'), ('restore_at_boot', 'yes'),
            ('trust', 'yes'), ('link_wait', '30s'), ('notify', 'restore'),
            ('model', 'opus'), ('effort', 'medium'), ('permission_mode', 'auto'))
PERMISSION_MODES = ('acceptEdits', 'auto', 'bypassPermissions', 'manual', 'dontAsk', 'plan', 'default')
NOTIFY_EVENTS = ('restore', 'close', 'exit')
CONF = {}             # the settings read by read_conf
POLL = 10             # getUpdates long-poll seconds (also how fast a stop is seen)
MAX_AGE = 600         # bot commands older than this (seconds) are ignored
HOME = os.path.expanduser('~')

class Fail(Exception):
    """A refused request: the message goes to the user (CLI or chat)."""

# ------------------------------------------------------------------ settings
def data_dir():
    return os.environ.get('TCLAUDE_HOME') or os.path.join(HOME, '.local', 'tclaude')

def claude_dir():
    return os.environ.get('TCLAUDE_CLAUDE_DIR') or os.path.join(HOME, '.claude')

def state_path(name):
    d = os.path.join(data_dir(), 'state')
    os.makedirs(d, mode=0o700, exist_ok=True)
    return os.path.join(d, name)

def read_conf():
    conf = {}
    path = os.path.join(data_dir(), 'conf', 'tclaude.conf')
    try:
        with open(path, 'r', encoding='utf-8') as fh:
            for line in fh:
                line = line.rstrip('\r\n')
                if not line or line.startswith('#') or '=' not in line:
                    continue
                key, val = line.split('=', 1)
                if key in CONF_KEYS:
                    conf[key] = val
    except FileNotFoundError:
        pass
    except OSError as exc:
        raise ZnFatal('Cannot read %s: %s' % (path, exc))
    conf.setdefault('claude_args', DEFAULT_ARGS)
    for key, default in ADVANCED:
        conf[key] = (conf.get(key) or default).strip()
    try:
        conf['interval_s'] = zn_interval(conf['interval'])
        conf['link_wait_s'] = zn_interval(os.environ.get('TCLAUDE_WAIT') or conf['link_wait'])
    except ValueError:
        raise ZnFatal('Invalid interval or link_wait in the settings (e.g. 30s, 2m)')
    if conf['interval_s'] < 10:
        raise ZnFatal('interval must be at least 10s')
    for key, ok in (('permission_mode', PERMISSION_MODES), ('on_close', ('forget', 'keep')), ('restore_at_boot', ('yes', 'no')),
                    ('trust', ('yes', 'no'))):
        if conf[key] not in ok:
            raise ZnFatal('Invalid %s: %s (%s)' % (key, conf[key], ' or '.join(ok)))
    events = [e.strip() for e in conf['notify'].split(',') if e.strip()]
    if events == ['none']:
        events = []
    for e in events:
        if e not in NOTIFY_EVENTS:
            raise ZnFatal('Invalid notify event: %s (%s, or none)' % (e, ', '.join(NOTIFY_EVENTS)))
    conf['notify_set'] = set(events)
    conf['base'] = os.path.realpath(os.path.expanduser(conf.get('base') or HOME))
    conf['user_ids'] = set(u.strip() for u in conf.get('users', '').split(',') if u.strip())
    ZN_SECRETS.append(conf.get('token', ''))
    CONF.clear()
    CONF.update(conf)
    return conf

def short(path):
    if path == HOME:
        return '~'
    return '~' + path[len(HOME):] if path.startswith(HOME + '/') else path

def when(ts, fmt='%Y-%m-%d %H:%M'):
    return time.strftime(fmt, time.localtime(ts)) if ts else '-'

# ------------------------------------------------------------------ records
class Store:
    """sessions.json under a lock: with Store() as s: s.data[name] = {...}."""

    def __enter__(self):
        self.fd = os.open(state_path('sessions.lock'), os.O_WRONLY | os.O_CREAT, 0o600)
        fcntl.flock(self.fd, fcntl.LOCK_EX)
        doc = zn_read_json(state_path('sessions.json')) or {}
        self.data = doc.get('sessions', {}) if isinstance(doc, dict) else {}
        self.before = json.dumps(self.data, sort_keys=True)
        return self

    def save(self):
        now = json.dumps(self.data, sort_keys=True)
        if now != self.before:
            zn_write_json(state_path('sessions.json'), {'sessions': self.data})
            self.before = now

    def __exit__(self, *exc):
        try:
            if exc[0] is None:
                self.save()
        finally:
            os.close(self.fd)

def boot_id():
    try:
        with open('/proc/sys/kernel/random/boot_id') as fh:
            return fh.read().strip()
    except OSError:
        return ''

def boot_time():
    try:
        with open('/proc/stat') as fh:
            for line in fh:
                if line.startswith('btime '):
                    return int(line.split()[1])
    except (OSError, ValueError):
        pass
    return 0

def closed_by_user(rec):
    """A record whose tmux session is gone: True if it was last seen in
    this boot (so it was closed on purpose, not lost to a reboot)."""
    if time.time() - (rec.get('starting') or 0) < 120:
        return False        # add/restore in progress
    if rec.get('boot'):
        return rec['boot'] == boot_id()
    return (rec.get('created') or 0) >= boot_time()   # records of v1.0.0

def on_closed(name, rec):
    """tmux session closed on purpose: forget the record, or (on_close=keep)
    mark it closed until rm or restore NAME."""
    if CONF.get('on_close') == 'keep':
        if not rec.get('closed'):
            update_record(name, closed=True, claude=False)
            rec['closed'] = True
            log('%s: its tmux session was closed, kept as closed (tclaude rm %s to forget it)' % (name, name))
        return
    forget(name)

def forget(name):
    with Store() as s:
        s.data.pop(name, None)
    log('%s: its tmux session was closed, forgotten' % name)

def records():
    with Store() as s:
        return dict(s.data)

def update_record(name, **fields):
    with Store() as s:
        if name in s.data:
            s.data[name].update(fields)

# ------------------------------------------------------------------ tmux / processes
def tmux(*args):
    try:
        return subprocess.run(['tmux'] + list(args), stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                              universal_newlines=True, timeout=20)
    except FileNotFoundError:
        raise Fail('tmux is not installed')

def tmux_ok(*args):
    r = tmux(*args)
    if r.returncode != 0:
        raise Fail('tmux %s failed: %s' % (args[0], r.stderr.strip() or r.returncode))
    return r.stdout

def tmux_exists(name):
    return tmux('has-session', '-t', '=' + name).returncode == 0

def tmux_ours(name):
    r = tmux('show-options', '-t', '=%s:' % name, '-v', TAG)
    return r.returncode == 0 and r.stdout.strip() == '1'

def tmux_created(name):
    r = tmux('display-message', '-p', '-t', '=%s:' % name, '#{session_created}')
    try:
        return int(r.stdout.strip())
    except ValueError:
        return 0

def pane_pids(name):
    r = tmux('list-panes', '-s', '-t', '=%s:' % name, '-F', '#{pane_pid}')
    return [int(p) for p in r.stdout.split() if p.isdigit()]

def screen(name, lines=300):
    return tmux('capture-pane', '-p', '-J', '-S', '-%d' % lines, '-t', '=%s:' % name).stdout

def proc_tree():
    """pid -> (ppid, comm) for every process we can see."""
    out = {}
    for d in os.listdir('/proc'):
        if not d.isdigit():
            continue
        try:
            with open('/proc/%s/stat' % d, 'r') as fh:
                stat = fh.read()
        except OSError:
            continue
        comm = stat[stat.find('(') + 1:stat.rfind(')')]
        rest = stat[stat.rfind(')') + 2:].split()
        out[int(d)] = (int(rest[1]), comm)
    return out

def descendants(pids, tree=None):
    tree = tree if tree is not None else proc_tree()
    kids = {}
    for pid, (ppid, _) in tree.items():
        kids.setdefault(ppid, []).append(pid)
    out, todo = [], list(pids)
    while todo:
        p = todo.pop(0)
        out.append(p)
        todo += kids.get(p, [])
    return out

def find_claude(name):
    """(pid, meta dict) of the Claude running in tmux session name, or (None, {})."""
    tree = proc_tree()
    for pid in descendants(pane_pids(name), tree):
        if tree.get(pid, (0, ''))[1] == 'claude':
            for p in descendants([pid], tree):
                meta = zn_read_json(os.path.join(claude_dir(), 'sessions', '%d.json' % p))
                if isinstance(meta, dict) and meta.get('sessionId'):
                    return pid, meta
            return pid, {}
    return None, {}

def transcript(sid):
    if not sid or not re.match(r'^[A-Za-z0-9_-]+$', sid):
        return None
    hits = glob.glob(os.path.join(claude_dir(), 'projects', '*', sid + '.jsonl'))
    return hits[0] if hits else None

def project_has_history(path):
    d = os.path.join(claude_dir(), 'projects', re.sub(r'[^A-Za-z0-9]', '-', path))
    return bool(glob.glob(os.path.join(d, '*.jsonl')))

def _text_of(content):
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        parts = [c.get('text', '') for c in content if isinstance(c, dict) and c.get('type') == 'text']
        return '\n'.join(p for p in parts if p)
    return ''

def last_messages(path, tail=1 << 20):
    """From a transcript: {'user': (ts, text), 'assistant': (ts, text), 'mode': str}."""
    out = {}
    try:
        with open(path, 'rb') as fh:
            fh.seek(0, 2)
            size = fh.tell()
            fh.seek(max(0, size - tail))
            data = fh.read().decode('utf-8', 'replace').splitlines()
    except OSError:
        return out
    for line in reversed(data):
        try:
            row = json.loads(line)
        except ValueError:
            continue
        if not isinstance(row, dict):
            continue
        kind = row.get('type')
        if kind == 'permission-mode' and 'mode' not in out:
            out['mode'] = row.get('permissionMode', '')
        if kind not in ('user', 'assistant') or kind in out or row.get('isMeta') or row.get('isSidechain'):
            continue
        text = _text_of((row.get('message') or {}).get('content')).strip()
        if not text or text.startswith('<'):
            continue
        out[kind] = (row.get('timestamp', ''), text)
        if 'user' in out and 'assistant' in out and 'mode' in out:
            break
    return out

def iso_local(ts):
    """'2026-12-09T14:40:03.559Z' -> local 'YYYY-MM-DD HH:MM'."""
    try:
        return when(calendar.timegm(time.strptime(ts[:19], '%Y-%m-%dT%H:%M:%S')))
    except (ValueError, TypeError, OverflowError):
        return ts or '-'

def clip(text, n):
    text = ' '.join(text.split())
    return text if len(text) <= n else text[:n - 1] + '…'

# ------------------------------------------------------------------ sessions
def check_name(name):
    if not NAME_RE.match(name or ''):
        raise Fail("Invalid name '%s': letters, digits, '-' and '_', up to 32, starting with a letter or digit"
                   % (name or ''))

def resolve_path(conf, path, from_bot):
    base = conf['base']
    if not path:
        full = base
    elif path.startswith('/'):
        full = path
    elif path == '~' or path.startswith('~/'):
        full = os.path.join(HOME, path[2:])
    else:
        full = os.path.join(base, path)
    full = os.path.realpath(full)
    if from_bot and full != base and not full.startswith(base.rstrip('/') + '/'):
        raise Fail('From Telegram only folders inside %s can be opened' % short(base))
    if not os.path.isdir(full):
        raise Fail('No such folder: %s' % short(full))
    return full

def claude_bin():
    path = shutil.which('claude')
    if not path:
        raise Fail('claude is not in PATH (%s)' % os.environ.get('PATH', ''))
    return path

def launch(name, rec, resume):
    """Type the claude command into the session's shell; wait for the
    Remote Control link. Returns (url or None, note)."""
    argv = [claude_bin(), '-n', name, '--remote-control', name] + list(rec.get('args') or []) + resume
    pnote = ''
    if rec.get('profile') == 'browser':
        browser_mcp_conf()
        try:
            pnote = open_window(name, rec)
        except (Fail, OSError) as exc:
            pnote = 'browser not started: %s' % exc
    tmux_ok('send-keys', '-t', '=%s:' % name, ' '.join(shlex.quote(a) for a in argv), 'Enter')
    wait = CONF.get('link_wait_s', 30)
    url, note, trusted, meta = None, '', False, {}
    end = time.monotonic() + wait
    while time.monotonic() < end:
        time.sleep(1)
        text = screen(name)
        hits = URL_RE.findall(text)
        if hits:
            url = hits[-1].rstrip('.,')
        _, meta = find_claude(name)
        if url and meta.get('sessionId'):
            break
        if not trusted and not url and TRUST_RE.search(text) and CONF.get('trust') == 'no':
            note = 'Claude asks whether to trust this folder: answer it in tmux attach -t %s' % name
        elif not trusted and not url and TRUST_RE.search(text):
            # The folder was chosen on purpose: answer Claude's trust question.
            trusted = answer_trust(name)
            note = 'accepted the folder trust question' if trusted else ''
    if not url and meta.get('bridgeSessionId'):
        url = 'https://claude.ai/code/' + meta['bridgeSessionId']
    fields = {'url': url or rec.get('url') or '', 'boot': boot_id(), 'claude': True, 'starting': 0}
    if meta.get('sessionId'):
        fields['sid'] = meta['sessionId']
    update_record(name, **fields)
    return url, '; '.join(x for x in (pnote, note) if x)

def answer_trust(name):
    """Move the menu cursor (the line with \u276f or >) to the 'Yes ... trust'
    option and confirm. False if the menu isn't fully drawn yet."""
    lines = screen(name, 0).splitlines()
    cur = yes = None
    for i, line in enumerate(lines):
        s = line.strip()
        if s.startswith(('\u276f', '>')):
            cur = i
        if re.search(r'\bYes\b.*\btrust', s, re.I) or re.search(r'\bYes, proceed\b', s):
            yes = i
    if cur is None or yes is None:
        return False
    keys = ['Down'] * (yes - cur) if yes >= cur else ['Up'] * (cur - yes)
    for k in keys + ['Enter']:
        tmux('send-keys', '-t', '=%s:' % name, k)
        time.sleep(0.2)
    return True

def screen_tail(name, n=8):
    lines = [x for x in screen(name, 0).splitlines() if x.strip()]
    return '\n'.join(lines[-n:])

def started_msg(name, path, url, note, verb):
    msg = '%s %s in %s' % (verb, name, short(path))
    if note:
        msg += ' (%s)' % note
    if url:
        return msg + '\nRemote Control: %s' % url
    return (msg + '\nNo Remote Control link seen yet; check with: tmux attach -t %s\n%s'
            % (name, screen_tail(name)))

def session_args(conf, extra):
    """Claude flags of a new session: claude_args, then --permission-mode,
    --model, --effort (unless 'default', or already given), then the extra
    flags."""
    base = shlex.split(conf.get('claude_args') or '')
    extra = list(extra or [])
    given = [a.split('=', 1)[0] for a in base + extra]
    out = list(base)
    for key, flag in (('permission_mode', '--permission-mode'), ('model', '--model'), ('effort', '--effort')):
        if conf[key] != 'default' and flag not in given:
            out += [flag, conf[key]]
    return out + extra

def check_start(profile):
    """Fail now, not after Claude started without its browser."""
    claude_bin()
    if profile == 'browser':
        check_browser_tools()
        if not browser_info():
            desktop_env()

def cmd_add(conf, name, path, extra, from_bot=False, profile=''):
    check_name(name)
    check_profile(profile)
    full = resolve_path(conf, path, from_bot)
    check_start(profile)
    return start_session(conf, name, full, profile, extra, '')

def start_session(conf, name, full, profile, extra, sid):
    """New record + tmux session + Claude; SID: the conversation to resume."""
    extra = list(extra or [])
    args = session_args(conf, profile_args(name, profile) + extra)
    with Store() as s:
        if name in s.data:
            raise Fail('Session %s already exists (see: tclaude ls)' % name)
        if tmux_exists(name):
            raise Fail('A tmux session named %s already exists (not started by tclaude)' % name)
        s.data[name] = {'path': full, 'args': args, 'extra': extra, 'profile': profile, 'created': int(time.time()),
                        'sid': sid, 'url': '', 'boot': boot_id(), 'claude': True, 'starting': int(time.time())}
    try:
        tmux_ok('new-session', '-d', '-s', name, '-c', full, '-x', '200', '-y', '50')
        tmux_ok('set-option', '-t', '=%s:' % name, TAG, '1')
    except Fail:
        with Store() as s:
            s.data.pop(name, None)
        raise
    url, note = launch(name, records()[name], ['--resume', sid] if sid else [])
    return started_msg(name, full, url, note, 'Resumed' if sid else 'Started')

def stop_tmux(name):
    """End Claude (Ctrl-C twice) and the tmux session; TERM what's left.
    Returns how many processes had to be terminated."""
    procs = descendants(pane_pids(name))
    for _ in range(2):
        tmux('send-keys', '-t', '=%s:' % name, 'C-c')
        time.sleep(1)
    time.sleep(1)
    tmux('kill-session', '-t', '=' + name)
    for _ in range(10):
        procs = [p for p in procs if os.path.exists('/proc/%d' % p)]
        if not procs:
            return 0
        time.sleep(1)
    for p in procs:
        try:
            os.kill(p, signal.SIGTERM)
        except OSError:
            pass
    return len(procs)

def cmd_rm(conf, name):
    check_name(name)
    rec = records().get(name)
    if rec is None:
        raise Fail('No tclaude session named %s (see: tclaude ls)' % name)
    msg = 'Removed %s' % name
    if rec.get('profile') == 'browser':
        close_window(name, rec)
    if tmux_exists(name):
        if not tmux_ours(name):
            with Store() as s:
                s.data.pop(name, None)
            return ('Removed the record of %s; the tmux session %s was not started by tclaude, left alone'
                    % (name, name))
        n = stop_tmux(name)
        if tmux_exists(name):
            raise Fail('Could not end tmux session %s' % name)
        msg = 'Stopped and removed %s (Claude + tmux)' % name
        if n:
            msg += ', %d leftover process(es) terminated' % n
    with Store() as s:
        s.data.pop(name, None)
    return msg

def session_state(name, rec):
    """(state text, claude pid, meta); refreshes the record: boot, whether
    Claude runs, sid, url. A session closed in this boot is forgotten
    (state 'closed')."""
    if not tmux_exists(name):
        if rec.get('closed') or closed_by_user(rec):
            on_closed(name, rec)
            return 'closed', None, {}
        return 'stopped', None, {}
    if not tmux_ours(name):
        return 'name taken', None, {}
    pid, meta = find_claude(name)
    fields = {}
    if rec.get('boot') != boot_id():
        fields['boot'] = boot_id()
    if rec.get('claude', True) != bool(pid) and not rec.get('starting'):
        fields['claude'] = bool(pid)
    if not pid:
        if fields:
            update_record(name, **fields)
            rec.update(fields)
        return 'no claude', None, {}
    if meta.get('sessionId') and meta['sessionId'] != rec.get('sid'):
        fields['sid'] = meta['sessionId']
    hits = URL_RE.findall(screen(name))
    url = hits[-1].rstrip('.,') if hits else ''
    if not url and meta.get('bridgeSessionId'):
        url = 'https://claude.ai/code/' + meta['bridgeSessionId']
    if url and url != rec.get('url'):
        fields['url'] = url
    if fields:
        update_record(name, **fields)
        rec.update(fields)
    st = meta.get('status')
    return ('running (%s)' % st) if st else 'running', pid, meta

def table(rows, head):
    w = [max(len(str(r[i])) for r in [head] + rows) for i in range(len(head))]
    fmt = '  '.join('%%-%ds' % x for x in w[:-1]) + '  %s'
    return '\n'.join(fmt % tuple(r) for r in [head] + rows)

def cmd_ls(conf, for_bot=False):
    recs = records()
    if not recs:
        return 'No sessions. Start one: %s' % ('/add NAME [PATH]' if for_bot else 'tclaude add NAME [PATH]')
    rows = []
    for name in sorted(recs):
        rec = recs[name]
        st, _, _ = session_state(name, rec)
        if st == 'closed' and not rec.get('closed'):
            continue        # forgotten
        rows.append((name, short(rec['path']), rec.get('profile') or '-', st, when(rec.get('created')),
                     rec.get('sid') or '-', rec.get('url') or '-'))
    if not rows:
        return cmd_ls(conf, for_bot)
    if for_bot:
        out = []
        for name, path, prof, st, created, sid, url in rows:
            out.append('• %s: %s, %s%s' % (name, st, path, ', ' + prof if prof != '-' else '')
                       + ''.join('\n  %s' % x for x in (sid, url) if x != '-'))
        return 'Sessions:\n' + '\n'.join(out)
    return table(rows, ('NAME', 'FOLDER', 'PROFILE', 'STATE', 'CREATED', 'CLAUDE ID', 'REMOTE CONTROL'))

def cmd_status_one(conf, name):
    check_name(name)
    rec = records().get(name)
    if rec is None:
        raise Fail('No tclaude session named %s (see: tclaude ls)' % name)
    st, pid, meta = session_state(name, rec)
    if st == 'closed' and not rec.get('closed'):
        raise Fail('%s was closed (its tmux session ended), so tclaude forgot it' % name)
    lines = [('Session', name), ('Folder', short(rec['path'])), ('State', st),
             ('Created', when(rec.get('created')))]
    if tmux_exists(name) and tmux_ours(name):
        lines.append(('tmux since', when(tmux_created(name))))
    if pid:
        lines.append(('Claude', 'pid %d%s' % (pid, ', v' + meta['version'] if meta.get('version') else '')))
        if meta.get('updatedAt'):
            lines.append(('Last active', when(meta['updatedAt'] / 1000.0)))
    if rec.get('profile') == 'browser':
        lines.append(('Profile', 'browser: %s' % browser_state(name, rec)))
    lines.append(('Conversation', rec.get('sid') or '-'))
    lines.append(('Remote Control', rec.get('url') or '-'))
    lines.append(('Claude flags', ' '.join(shlex.quote(a) for a in rec.get('args') or []) or '-'))
    tr = transcript(rec.get('sid'))
    if tr:
        msgs = last_messages(tr)
        if msgs.get('mode'):
            lines.append(('Permission mode', msgs['mode']))
        for kind, label in (('user', 'Last prompt'), ('assistant', 'Last reply')):
            if kind in msgs:
                ts, text = msgs[kind]
                lines.append((label, '[%s] %s' % (iso_local(ts), clip(text, 300))))
    lines.append(('Attach', 'tmux attach -t %s' % name))
    w = max(len(k) for k, _ in lines)
    return '\n'.join('%-*s  %s' % (w + 1, k + ':', v) for k, v in lines)

def cmd_status_all(conf):
    tok = conf.get('token')
    if tok:
        code, who = get_me(conf)
        bot = ('@' + who) if code == 0 else ('token rejected by Telegram' if code == 2 else 'no answer: %s' % who)
    else:
        bot = 'not configured (tclaude config)'
    users = ', '.join(sorted(conf['user_ids'])) or 'anyone in the chat'
    rows = [('Bot', bot), ('Chat', conf.get('chat') or '-'), ('Users', users),
            ('Base folder', short(conf['base'])), ('Claude flags', conf.get('claude_args') or '-'),
            ('Save every', conf['interval']), ('On close', conf['on_close']),
            ('Boot restore', conf['restore_at_boot']), ('Trust folder', conf['trust']),
            ('Link wait', conf['link_wait']), ('Permissions', conf['permission_mode']),
            ('Model', conf['model']), ('Effort', conf['effort']), ('Notify', ', '.join(sorted(conf['notify_set'])) or 'none')]
    return '\n'.join('%-13s %s' % (k + ':', v) for k, v in rows) + '\n\n' + cmd_ls(conf)

def cmd_save(conf):
    recs = records()
    if not recs:
        return 'No sessions to save'
    out = []
    for name in sorted(recs):
        st, _, _ = session_state(name, recs[name])
        out.append('%s: %s' % (name, 'closed, forgotten' if st == 'closed' and not recs[name].get('closed') else st))
    return 'Saved:\n' + '\n'.join(out)

def resume_args(rec):
    if transcript(rec.get('sid')):
        return ['--resume', rec['sid']]
    if not rec.get('sid') and project_has_history(rec['path']):
        return ['--continue']
    return []

def cmd_restore(conf, names, auto=False):
    """Bring back sessions lost to a reboot, as they were: tmux + Claude, or
    the tmux shell alone if Claude wasn't running. Sessions closed in this
    boot are forgotten instead. A NAME given whose tmux session is open but
    has no Claude gets Claude started again."""
    recs = records()
    for n in names:
        check_name(n)
        if n not in recs:
            raise Fail('No tclaude session named %s (see: tclaude ls)' % n)
    out = []
    for name in sorted(names or recs):
        rec = recs[name]
        if tmux_exists(name):
            if not tmux_ours(name):
                out.append('%s: skipped, a tmux session of that name was not started by tclaude' % name)
                continue
            if find_claude(name)[0]:
                if names:
                    msg = '%s: already running' % name
                    if rec.get('profile') == 'browser':
                        try:
                            msg += ' (%s)' % open_window(name, rec)
                        except (Fail, OSError) as exc:
                            msg += ' (browser: %s)' % exc
                    out.append(msg)
                continue
            if not names:
                continue        # an open shell without Claude is a state to keep
            what = 'Restarted Claude in'
        else:
            if rec.get('closed') and not names:
                continue        # kept as closed: only restore NAME brings it back
            if not rec.get('closed') and closed_by_user(rec):
                on_closed(name, rec)
                if names and not rec.get('closed'):
                    out.append('%s: its tmux session was closed, so tclaude forgot it' % name)
                    continue
                if not names:
                    continue
            if not os.path.isdir(rec['path']):
                out.append('%s: skipped, folder %s is gone' % (name, short(rec['path'])))
                continue
            try:
                update_record(name, starting=int(time.time()), closed=False)
                tmux_ok('new-session', '-d', '-s', name, '-c', rec['path'], '-x', '200', '-y', '50')
                tmux_ok('set-option', '-t', '=%s:' % name, TAG, '1')
            except Fail as exc:
                out.append('%s: %s' % (name, exc))
                continue
            if not rec.get('claude', True) and not names:
                update_record(name, boot=boot_id(), claude=False, starting=0)
                out.append('Restored %s in %s (tmux only: Claude was not running)' % (name, short(rec['path'])))
                continue
            what = 'Restored'
        try:
            url, note = launch(name, rec, resume_args(rec))
        except Fail as exc:
            update_record(name, starting=0)
            out.append('%s: %s' % (name, exc))
            continue
        out.append(started_msg(name, rec['path'], url, note, what))
    if not out and not auto:
        return 'Nothing to restore'
    return '\n'.join(out)

# ------------------------------------------------------------------ restart
def session_extra(conf, rec):
    """The Claude flags given to add after --. Records of v1.3 and older only
    have the joined flags: claude_args, permission mode/model/effort (in that
    order), profile flags, extra flags; take the last part of those."""
    if 'extra' in rec:
        return list(rec['extra'])
    args = list(rec.get('args') or [])
    if rec.get('profile') == 'browser' and '--append-system-prompt' in args:
        return args[args.index('--append-system-prompt') + 2:]
    order = ('--permission-mode', '--model', '--effort')
    first = [i for i, a in enumerate(args) if a in order]
    if not first:
        base = shlex.split(conf.get('claude_args') or '')
        return args[len(base):] if args[:len(base)] == base else args
    i, rank = first[0], -1
    while i < len(args) and args[i] in order and order.index(args[i]) > rank:
        rank = order.index(args[i])
        i += 2
    return args[i:]

def exit_claude(name):
    """End the Claude in tmux session NAME, keeping the session: Ctrl-C (the
    first ones may only stop its work or clear its input), then TERM."""
    for _ in range(6):
        tmux('send-keys', '-t', '=%s:' % name, 'C-c')
        time.sleep(1)
        if not find_claude(name)[0]:
            return
    for i in range(10):
        pid = find_claude(name)[0]
        if not pid:
            return
        if i == 0:
            try:
                os.kill(pid, signal.SIGTERM)
            except OSError:
                pass
        time.sleep(1)
    raise Fail('Claude in %s does not exit, end it yourself: tmux attach -t %s' % (name, name))

def cmd_restart(conf, args):
    """Exit Claude and start it again with the current settings, in the same
    conversation; -p PROFILE also gives the session that profile."""
    args, profile = take_profile(args)
    force = '-f' in args
    args = [a for a in args if a != '-f']
    if len(args) != 1:
        raise Fail('Usage: restart [-f] NAME [-p PROFILE]')
    name = args[0]
    check_name(name)
    rec = records().get(name)
    if rec is None:
        raise Fail('No tclaude session named %s (see: tclaude ls)' % name)
    old = rec.get('profile') or ''
    profile = profile or old
    if profile != old:
        check_start(profile)    # can take a while: before looking at what Claude does
    st, pid, meta = session_state(name, rec)
    if st == 'closed' and not rec.get('closed'):
        raise Fail('%s was closed (its tmux session ended), so tclaude forgot it' % name)
    if st == 'name taken':
        raise Fail('The tmux session %s was not started by tclaude' % name)
    if tmux_exists(name) and os.getpid() in descendants(pane_pids(name)):
        raise Fail('%s can\'t be restarted from inside itself: use another terminal or Telegram' % name)
    # shell: idle, but a command it started still runs in the background
    if pid and meta.get('status') in ('busy', 'shell') and not force:
        raise Fail('%s is working; wait until it is done, or stop its work with: restart -f %s' % (name, name))
    extra = session_extra(conf, rec)
    new = session_args(conf, profile_args(name, profile) + extra)
    if pid:
        update_record(name, starting=int(time.time()))
        try:
            exit_claude(name)
        except Fail:
            update_record(name, starting=0)
            raise
    update_record(name, args=new, extra=extra, profile=profile)
    return cmd_restore(conf, [name])

# ------------------------------------------------------------------ history
def conversation(path, tail=1 << 18):
    """What a transcript says about itself: {sid, name, title, prompt, ts
    (epoch), path (folder it belongs to)}; None if it has no prompt. Claude
    repeats the name and last prompt every turn, so its ends are enough."""
    try:
        with open(path, 'rb') as fh:
            head = fh.read(1 << 17)
            size = fh.seek(0, 2)
            fh.seek(max(len(head), size - tail))
            data = fh.read()
            mtime = os.fstat(fh.fileno()).st_mtime
    except OSError:
        return None
    out = {'sid': os.path.basename(path)[:-6], 'name': '', 'title': '', 'prompt': '', 'ts': 0, 'path': ''}
    folder = os.path.basename(os.path.dirname(path))
    first = typed = ''
    for line in (head + b'\n' + data).decode('utf-8', 'replace').split('\n'):
        try:
            row = json.loads(line)
        except ValueError:
            continue            # cut off by the read, or not a record
        if not isinstance(row, dict):
            continue
        kind = row.get('type')
        cwd = row.get('cwd')
        if isinstance(cwd, str) and cwd:
            first = first or cwd
            if not out['path'] and re.sub(r'[^A-Za-z0-9]', '-', cwd) == folder:
                out['path'] = cwd
        for want, key, field in (('custom-title', 'name', 'customTitle'), ('agent-name', 'name', 'agentName'),
                                 ('ai-title', 'title', 'aiTitle'), ('last-prompt', 'prompt', 'lastPrompt')):
            if kind == want and row.get(field):
                out[key] = str(row[field])
        if kind in ('user', 'assistant') and not row.get('isSidechain'):
            try:
                out['ts'] = calendar.timegm(time.strptime(row['timestamp'][:19], '%Y-%m-%dT%H:%M:%S'))
            except (KeyError, TypeError, ValueError):
                pass
            text = _text_of((row.get('message') or {}).get('content')).strip()
            if kind == 'user' and text and not row.get('isMeta') and not text.startswith('<'):
                typed = text
    out['prompt'] = out['prompt'] or typed
    out['path'] = out['path'] or first
    out['ts'] = out['ts'] or mtime
    if not out['prompt']:
        return None
    if not out['name'] and size > tail and tail < 1 << 23:
        return conversation(path, 1 << 23)      # one very long turn at the end
    return out

def in_base(conf, path):
    full = os.path.realpath(path)
    return full == conf['base'] or full.startswith(conf['base'].rstrip('/') + '/')

def open_conversations():
    """conversation id -> where it is open (or kept): a tclaude session name,
    or '' for a Claude tclaude didn't start."""
    out = {}
    for path in glob.glob(os.path.join(claude_dir(), 'sessions', '*.json')):
        meta = zn_read_json(path)
        pid = os.path.basename(path)[:-5]
        if isinstance(meta, dict) and meta.get('sessionId') and pid.isdigit() and os.path.exists('/proc/' + pid):
            out[meta['sessionId']] = ''
    for name, rec in records().items():
        st, _, _ = session_state(name, rec)     # refreshes rec['sid']
        if rec.get('sid') and (st != 'closed' or rec.get('closed')):
            out[rec['sid']] = name
    return out

def cmd_history(conf, args, for_bot=False):
    count = 10 if for_bot else 20
    if len(args) > 1 or (args and args[0] != 'all' and not re.match(r'^[1-9][0-9]{0,5}$', args[0])):
        raise Fail('Usage: history [COUNT|all]')
    if args:
        count = 10 ** 6 if args[0] == 'all' else int(args[0])
    if for_bot:
        count = min(count, 15)      # what fits in a Telegram message
    convs = [conversation(p) for p in glob.glob(os.path.join(claude_dir(), 'projects', '*', '*.jsonl'))]
    convs = [c for c in convs if c and (not for_bot or in_base(conf, c['path']))]
    convs.sort(key=lambda c: c['ts'], reverse=True)
    if not convs:
        return 'No conversations found'
    opened = open_conversations()
    rows = []
    for c in convs[:count]:
        where = opened.get(c['sid'])
        rows.append((c['sid'], clip(c['name'] or '-', 24), short(c['path']) if c['path'] else '-', when(c['ts']),
                     '-' if where is None else where or 'other', clip(c['title'] or c['prompt'], 60)))
    more = '%d of %d conversations' % (len(rows), len(convs))
    if for_bot:
        return ('Conversations, newest first (%s):\n' % more + '\n'.join(
            '• %s: %s, %s%s\n  %s\n  %s' % (name, path, ts, '' if where == '-' else ', open in ' + where, text, sid)
            for sid, name, path, ts, where, text in rows) + '\nOpen one: /resume ID [-n NAME] [-p browser]')
    out = table(rows, ('ID', 'NAME', 'FOLDER', 'LAST MESSAGE', 'OPEN IN', 'ABOUT'))
    return out + ('\n\n%s (tclaude history all)' % more if len(rows) < len(convs) else '')

def take_name(args):
    """Remove -n NAME from args."""
    if '-n' not in args:
        return args, ''
    i = args.index('-n')
    if i + 1 >= len(args):
        raise Fail('-n needs a name')
    check_name(args[i + 1])
    return args[:i] + args[i + 2:], args[i + 1]

def cmd_resume(conf, args, extra, from_bot=False):
    args, profile = take_profile(args)
    args, name = take_name(args)
    if len(args) != 1:
        raise Fail('Usage: resume ID [-n NAME] [-p PROFILE] (ids: tclaude history)')
    sid = args[0].lower()
    if not re.match(r'^[0-9a-f][0-9a-f-]{3,35}$', sid):
        raise Fail("Invalid conversation id '%s' (see: tclaude history); its first characters are enough, at least 4"
                   % clip(args[0], 40))
    hits = glob.glob(os.path.join(claude_dir(), 'projects', '*', sid + '*.jsonl'))
    if len(set(os.path.basename(h) for h in hits)) > 1:
        raise Fail('More than one conversation starts with %s, give more of the id' % sid)
    conv = conversation(hits[0]) if hits else None
    if not conv or (from_bot and not in_base(conf, conv['path'])):
        raise Fail('No conversation %s (see: tclaude history)' % sid)
    sid = conv['sid']
    where = open_conversations().get(sid)
    if where:
        raise Fail('This conversation belongs to session %s: use restore %s or restart %s, or rm %s first to open it '
                   'another way (rm keeps the conversation)' % (where, where, where, where))
    if where == '':
        raise Fail('This conversation is open in a Claude that tclaude did not start; exit that one first')
    if not name:
        # Names given in Claude itself may have characters tclaude can't use.
        name = re.sub(r'[^A-Za-z0-9_-]+', '-', conv['name']).strip('-_')[:32]
        if not name:
            raise Fail('This conversation has no name, give one: resume %s -n NAME' % sid)
    if name in records() or tmux_exists(name):
        raise Fail('The name %s is in use, give another: resume %s -n NAME' % (name, sid))
    if not os.path.isdir(conv['path']):
        raise Fail('The folder of this conversation is gone: %s' % short(conv['path']))
    check_start(profile)
    return start_session(conf, name, conv['path'], profile, extra, sid)

# ------------------------------------------------------------------ profiles
# A profile adds tools to a session. Only one so far, built in:
#   browser   one shared Chromium (profile folder $TCLAUDE_HOME/browser/profile,
#             DevTools on 127.0.0.1:BROWSER_PORT), a window per session, and
#             the chrome-devtools MCP server in Claude, attached to it.
PROFILES = ('browser',)
BROWSER_MCP = 'chrome-devtools-mcp@latest'
BROWSER_BINS = ('chromium', 'chromium-browser', 'google-chrome-stable', 'google-chrome')

def check_profile(profile):
    if profile and profile not in PROFILES:
        raise Fail('Unknown profile %s (profiles: %s)' % (profile, ', '.join(PROFILES)))

def browser_port():
    return int(os.environ.get('TCLAUDE_BROWSER_PORT') or 9333)

def browser_dir():
    d = os.path.join(data_dir(), 'browser')
    os.makedirs(d, mode=0o700, exist_ok=True)
    return d

def browser_bin():
    for b in ([os.environ['TCLAUDE_BROWSER']] if os.environ.get('TCLAUDE_BROWSER') else BROWSER_BINS):
        path = shutil.which(b)
        if path:
            return path
    raise Fail('No Chromium found: install it (Debian: sudo apt-get install chromium)')

def desktop_env():
    """The environment for the browser: DISPLAY/WAYLAND_DISPLAY/XAUTHORITY
    from this process, else from the systemd user manager (the service may
    have started before the desktop login)."""
    env = dict(os.environ)
    if not (env.get('DISPLAY') or env.get('WAYLAND_DISPLAY')):
        try:
            out = subprocess.run(['systemctl', '--user', 'show-environment'], stdout=subprocess.PIPE,
                                 stderr=subprocess.DEVNULL, universal_newlines=True, timeout=10).stdout
        except (OSError, subprocess.SubprocessError):
            out = ''
        for line in out.splitlines():
            k, _, v = line.partition('=')
            if k in ('DISPLAY', 'WAYLAND_DISPLAY', 'XAUTHORITY', 'XDG_RUNTIME_DIR', 'DBUS_SESSION_BUS_ADDRESS'):
                env.setdefault(k, v)
    if not (env.get('DISPLAY') or env.get('WAYLAND_DISPLAY')):
        raise Fail('No desktop to show the browser on (DISPLAY is not set): log in to the desktop first')
    return env

class Cdp:
    """Minimal Chrome DevTools Protocol client: one WebSocket to the browser
    target, JSON commands, replies matched by id (events are skipped)."""

    def __init__(self, ws_url, timeout=15):
        u = urllib.parse.urlparse(ws_url)
        self.sock = socket.create_connection((u.hostname, u.port or 80), timeout=timeout)
        key = base64.b64encode(os.urandom(16)).decode()
        self.sock.sendall(('GET %s HTTP/1.1\r\nHost: %s:%s\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n'
                           'Sec-WebSocket-Key: %s\r\nSec-WebSocket-Version: 13\r\n\r\n'
                           % (u.path or '/', u.hostname, u.port, key)).encode())
        head = b''
        while b'\r\n\r\n' not in head:
            chunk = self.sock.recv(4096)
            if not chunk:
                raise OSError('DevTools closed the connection')
            head += chunk
        head, self.buf = head.split(b'\r\n\r\n', 1)
        if b' 101 ' not in head.split(b'\r\n', 1)[0]:
            raise OSError('DevTools refused the WebSocket: %s' % head.split(b'\r\n', 1)[0].decode('latin-1'))
        self.next_id = 0

    def _read(self, n):
        while len(self.buf) < n:
            chunk = self.sock.recv(65536)
            if not chunk:
                raise OSError('DevTools closed the connection')
            self.buf += chunk
        out, self.buf = self.buf[:n], self.buf[n:]
        return out

    def _frame(self):
        b0, b1 = self._read(2)
        n = b1 & 0x7f
        if n == 126:
            n = struct.unpack('>H', self._read(2))[0]
        elif n == 127:
            n = struct.unpack('>Q', self._read(8))[0]
        mask = self._read(4) if b1 & 0x80 else None
        data = self._read(n)
        if mask:
            data = bytes(c ^ mask[i % 4] for i, c in enumerate(data))
        return b0 & 0x80, b0 & 0x0f, data

    def _message(self):
        parts = []
        while True:
            fin, op, data = self._frame()
            if op == 8:
                raise OSError('DevTools closed the connection')
            if op == 9:         # ping: answer, keep reading
                self._send(10, data)
                continue
            if op in (0, 1, 2):
                parts.append(data)
                if fin:
                    return b''.join(parts)

    def _send(self, op, data):
        n = len(data)
        if n < 126:
            head = struct.pack('>BB', 0x80 | op, 0x80 | n)
        elif n < 1 << 16:
            head = struct.pack('>BBH', 0x80 | op, 0x80 | 126, n)
        else:
            head = struct.pack('>BBQ', 0x80 | op, 0x80 | 127, n)
        mask = os.urandom(4)
        self.sock.sendall(head + mask + bytes(c ^ mask[i % 4] for i, c in enumerate(data)))

    def call(self, method, **params):
        self.next_id += 1
        my = self.next_id
        self._send(1, json.dumps({'id': my, 'method': method, 'params': params}).encode())
        while True:
            msg = json.loads(self._message().decode('utf-8', 'replace'))
            if msg.get('id') == my:
                if 'error' in msg:
                    raise OSError('%s: %s' % (method, msg['error'].get('message', msg['error'])))
                return msg.get('result') or {}

    def close(self):
        try:
            self.sock.close()
        except OSError:
            pass

def devtools_version():
    """/json/version of whatever listens on our port, or None."""
    status, body, _ = zn_get('http://127.0.0.1:%d/json/version' % browser_port(), timeout=3)
    if status != 200:
        return None
    try:
        info = json.loads(body.decode('utf-8', 'replace'))
    except ValueError:
        info = {}
    if not info.get('webSocketDebuggerUrl'):
        raise Fail('Port %d is used by something else than a browser' % browser_port())
    return info

def browser_info():
    """/json/version of our browser, or None if nothing answers. Fails if
    another browser answers: ours is the one whose id (new at every start)
    tclaude saved when it started it."""
    info = devtools_version()
    if not info:
        return None
    try:
        with open(os.path.join(browser_dir(), 'current')) as fh:
            ours = fh.read().strip() == browser_id(info)
    except OSError:
        ours = False
    if not ours:
        raise Fail('Port %d is used by another browser, not tclaude\'s (set TCLAUDE_BROWSER_PORT)' % browser_port())
    return info

def cdp():
    info = browser_info()
    if not info:
        raise Fail('The browser is not running')
    return Cdp(info['webSocketDebuggerUrl'])

def window_url(name):
    return 'data:text/html,<title>tclaude: %s</title><h2>tclaude session %s</h2>' % (name, name)

def browser_id(info):
    """Changes with every browser start: a window id is only valid with it."""
    return info['webSocketDebuggerUrl'].rsplit('/', 1)[-1]

def ensure_browser(first=''):
    """Start the shared browser if it isn't running; its first window is
    for session FIRST. Returns True if it was started."""
    if browser_info():
        return False
    prof = os.path.join(browser_dir(), 'profile')
    argv = [browser_bin(), '--user-data-dir=' + prof, '--remote-debugging-address=127.0.0.1',
            '--remote-debugging-port=%d' % browser_port(), '--no-first-run', '--no-default-browser-check',
            window_url(first) if first else 'about:blank']
    env = desktop_env()
    with open(os.path.join(browser_dir(), 'browser.log'), 'ab') as logf:
        subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=logf, stderr=logf, env=env,
                         start_new_session=True, cwd=browser_dir())
    end = time.monotonic() + 20
    while time.monotonic() < end:
        time.sleep(0.5)
        info = devtools_version()
        if info:
            with open(os.path.join(browser_dir(), 'current'), 'w') as fh:
                fh.write(browser_id(info) + '\n')
            return True
    raise Fail('The browser did not start (see %s)' % short(os.path.join(browser_dir(), 'browser.log')))

def page_targets(c):
    return [t for t in c.call('Target.getTargets').get('targetInfos', []) if t.get('type') == 'page']

def session_window(c, info, name, rec):
    """Window id of session NAME in this browser run, or None."""
    win = rec.get('window') or []
    if len(win) == 2 and win[0] == browser_id(info):
        ids = set()
        for t in page_targets(c):
            try:
                ids.add(c.call('Browser.getWindowForTarget', targetId=t['targetId'])['windowId'])
            except OSError:
                pass
        if win[1] in ids:
            return win[1]
    return None

def window_missing(rec):
    """True if the session has had no window in this browser run (or the
    browser is down), e.g. after a reboot. A window the user closed is not
    missing: the record still has this run's browser id."""
    info = browser_info()
    return not info or (rec.get('window') or [None])[0] != browser_id(info)

def open_window(name, rec):
    """Make sure the browser runs and session NAME has its window. Returns a
    short note for the user."""
    started = ensure_browser(first=name)
    info = browser_info()
    c = Cdp(info['webSocketDebuggerUrl'])
    try:
        if session_window(c, info, name, rec):
            return 'browser window already open'
        target = None
        if started:     # the browser's first window was opened for this session
            for t in page_targets(c):
                if t.get('url') == window_url(name):
                    target = t['targetId']
        if not target:
            target = c.call('Target.createTarget', url=window_url(name), newWindow=True)['targetId']
        wid = c.call('Browser.getWindowForTarget', targetId=target)['windowId']
    finally:
        c.close()
    update_record(name, window=[browser_id(info), wid])
    rec['window'] = [browser_id(info), wid]
    return 'browser started, window opened' if started else 'browser window opened'

def close_window(name, rec):
    """Close session NAME's window; the browser itself when no other browser
    session is left. Never fails: a gone browser is fine."""
    try:
        info = browser_info()
        if not info:
            return
        c = Cdp(info['webSocketDebuggerUrl'])
        try:
            wid = session_window(c, info, name, rec)
            others = [n for n, r in records().items() if n != name and r.get('profile') == 'browser']
            if not others:
                c.call('Browser.close')
                return
            if wid is None:
                return
            for t in page_targets(c):
                try:
                    if c.call('Browser.getWindowForTarget', targetId=t['targetId'])['windowId'] == wid:
                        c.call('Target.closeTarget', targetId=t['targetId'])
                except OSError:
                    pass
        finally:
            c.close()
    except (Fail, OSError) as exc:
        log_warn('%s: could not close its browser window: %s' % (name, exc))

def browser_state(name, rec):
    try:
        info = browser_info()
        if not info:
            return 'browser not running (tclaude restore %s starts it)' % name
        c = Cdp(info['webSocketDebuggerUrl'])
        try:
            wid = session_window(c, info, name, rec)
        finally:
            c.close()
        return ('window open, DevTools on 127.0.0.1:%d' % browser_port() if wid
                else 'browser running, but this session has no window (tclaude restore %s)' % name)
    except (Fail, OSError) as exc:
        return str(exc)

def browser_prompt(name):
    return ('You have a Chromium browser through the chrome-devtools MCP server. It is shared with other '
            'Claude sessions (same profile and logins, one window each). Your window is the one whose first '
            'tab is titled "tclaude: %s". Use only that tab and the pages you open yourself; never use, '
            'navigate or close tabs of other sessions, and never close the browser.' % name)

def browser_mcp_conf():
    """Write the MCP config the browser sessions use (rewritten every start,
    so a changed port applies on the next start); returns its path."""
    path = os.path.join(browser_dir(), 'mcp.json')
    doc = {'mcpServers': {'chrome-devtools': {
        'command': 'npx',
        'args': ['-y', BROWSER_MCP, '--browser-url=http://127.0.0.1:%d' % browser_port(),
                 '--no-usage-statistics', '--no-performance-crux']}}}
    zn_write_json(path, doc)
    return path

def check_browser_tools():
    """Fail early if the browser profile can't work here: no Chromium, no
    npx, or the MCP server can't be fetched (first run downloads it)."""
    browser_bin()
    if not shutil.which('npx'):
        raise Fail('npx not found: the browser profile needs Node.js (Debian: sudo apt-get install nodejs npm)')
    try:
        r = subprocess.run(['npx', '-y', BROWSER_MCP, '--help'], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                           stderr=subprocess.PIPE, universal_newlines=True, timeout=300)
    except subprocess.TimeoutExpired:
        raise Fail('Getting %s with npx took over 5 minutes' % BROWSER_MCP)
    except OSError as exc:
        raise Fail('Could not run npx: %s' % exc)
    if r.returncode != 0:
        raise Fail('npx could not run %s: %s' % (BROWSER_MCP, (r.stderr.strip().splitlines() or ['?'])[-1]))

def profile_args(name, profile):
    """Claude flags a profile adds (stored in the session record)."""
    if profile == 'browser':
        return ['--mcp-config', browser_mcp_conf(), '--append-system-prompt', browser_prompt(name)]
    return []

# ------------------------------------------------------------------ Telegram
def api(conf, method, fields, timeout=20):
    base = (os.environ.get('TCLAUDE_API_URL') or 'https://api.telegram.org').rstrip('/')
    return zn_post_form('%s/bot%s/%s' % (base, conf['token'], method), fields, timeout=timeout)

def get_me(conf):
    """(0, username) | (2, error) if the token is rejected | (1, error)."""
    status, doc, err = api(conf, 'getMe', {}, timeout=10)
    if doc and doc.get('ok'):
        return 0, doc['result'].get('username', '')
    if status in (401, 404):
        return 2, (doc or {}).get('description', err)
    return 1, (doc or {}).get('description') or err or 'HTTP %s' % status

def send(conf, text, reply_to=None):
    fields = {'chat_id': conf['chat'], 'text': text[:4000], 'disable_web_page_preview': 'true'}
    if reply_to:
        fields['reply_to_message_id'] = str(reply_to)
        fields['allow_sending_without_reply'] = 'true'
    status, doc, err = api(conf, 'sendMessage', fields)
    if not (doc and doc.get('ok')):
        log_warn('Telegram sendMessage failed: %s' % ((doc or {}).get('description') or err or status))

BOT_HELP = """tclaude: Claude Code sessions in tmux, with Remote Control
/add NAME [PATH] [-p PROFILE]: start a session (PATH inside the base folder, default: the base folder)
   -p browser: with a Chromium window and the chrome-devtools MCP (logins shared by all browser sessions)
/rm NAME: end Claude and its tmux session
/ls: list sessions, with their conversation ids
/status NAME: details of one session, with its last messages
/restore [NAME]: bring back stopped sessions
/restart [-f] NAME [-p PROFILE]: restart Claude with the current settings, same conversation (-f: even if it is working; -p browser: also give it a browser)
/history [COUNT]: past conversations, with their ids
/resume ID [-n NAME] [-p PROFILE]: open a past conversation in a new session (default: its old name)
/save: save the state of every session now
/help: this list"""

def take_profile(args):
    """Remove -p PROFILE (or -pPROFILE, --profile[=]PROFILE) from args."""
    out, profile, i = [], '', 0
    while i < len(args):
        a = args[i]
        if a in ('-p', '--profile'):
            if i + 1 >= len(args):
                raise Fail('%s needs a profile name (profiles: %s)' % (a, ', '.join(PROFILES)))
            profile, i = args[i + 1], i + 2
            continue
        if a.startswith('--profile='):
            profile = a.split('=', 1)[1]
        elif a.startswith('-p') and len(a) > 2:
            profile = a[2:]
        else:
            out.append(a)
        i += 1
    check_profile(profile)
    return out, profile

def bot_command(conf, text):
    m = re.match(r'^/(\w+)(?:@\w+)?(?:\s+(.*))?$', text.strip(), re.S)
    if not m:
        return BOT_HELP
    cmd, rest = m.group(1).lower(), (m.group(2) or '').strip()
    try:
        args = shlex.split(rest)
    except ValueError:
        args = rest.split()
    if cmd == 'add':
        args, profile = take_profile(args)
        if not 1 <= len(args) <= 2:
            raise Fail('Usage: /add NAME [PATH] [-p PROFILE]')
        return cmd_add(conf, args[0], args[1] if len(args) > 1 else '', [], from_bot=True, profile=profile)
    if cmd == 'rm':
        if len(args) != 1:
            raise Fail('Usage: /rm NAME')
        return cmd_rm(conf, args[0])
    if cmd in ('ls', 'list'):
        return cmd_ls(conf, for_bot=True)
    if cmd == 'status':
        if len(args) != 1:
            return cmd_ls(conf, for_bot=True)
        return cmd_status_one(conf, args[0])
    if cmd == 'restore':
        return cmd_restore(conf, args)
    if cmd == 'restart':
        return cmd_restart(conf, args)
    if cmd == 'history':
        return cmd_history(conf, args, for_bot=True)
    if cmd == 'resume':
        return cmd_resume(conf, args, [], from_bot=True)
    if cmd == 'save':
        return cmd_save(conf)
    if cmd in ('help', 'start'):
        return BOT_HELP
    return 'Unknown command /%s, see /help' % cmd

class Bot:
    def __init__(self, conf, stop):
        self.conf, self.stop = conf, stop
        self.me = ''
        doc = zn_read_json(state_path('bot.json')) or {}
        self.offset = int(doc.get('offset') or 0)
        self.backoff = 0

    def poll_once(self):
        if not self.me:
            code, who = get_me(self.conf)
            if code != 0:
                return self.fail('getMe: %s' % who)
            self.me = who
            log('Telegram bot @%s, chat %s' % (who, self.conf['chat']))
        status, doc, err = api(self.conf, 'getUpdates', {
            'offset': str(self.offset), 'timeout': str(POLL),
            'allowed_updates': json.dumps(['message'])}, timeout=POLL + 15)
        if not (doc and doc.get('ok')):
            why = (doc or {}).get('description') or err or 'HTTP %s' % status
            if status == 409:
                why += ' (another program is polling with this bot token)'
            return self.fail('getUpdates: %s' % why)
        self.backoff = 0
        for upd in doc.get('result', []):
            self.offset = upd['update_id'] + 1
            # Saved before handling: a crash never repeats a command.
            zn_write_json(state_path('bot.json'), {'offset': self.offset})
            self.handle(upd.get('message') or {})

    def fail(self, why):
        self.backoff = min(60, self.backoff * 2 or 5)
        log_warn('%s; retrying in %ds' % (why, self.backoff))
        self.stop.sleep(self.backoff)

    def handle(self, msg):
        text = msg.get('text') or ''
        if not text.startswith('/'):
            return
        chat = str((msg.get('chat') or {}).get('id', ''))
        user = str((msg.get('from') or {}).get('id', ''))
        if chat != str(self.conf['chat']):
            log_warn('Ignored a message from chat %s (not the configured chat)' % chat)
            return
        if self.conf['user_ids'] and user not in self.conf['user_ids']:
            log_warn('Ignored a command from user %s (not in the allowed users)' % user)
            return
        m = re.match(r'^/\w+@(\w+)', text)
        if m and m.group(1).lower() != self.me.lower():
            return
        if time.time() - int(msg.get('date') or 0) > MAX_AGE:
            log_warn('Ignored an old command (%s): %s' % (when(msg.get('date')), clip(text, 60)))
            return
        log('Command from user %s: %s' % (user, clip(text, 100)))
        try:
            reply = bot_command(self.conf, text)
        except Fail as exc:
            reply = str(exc)
        except Exception as exc:  # keep the bot alive, tell the chat
            log_error('Command failed: %r' % exc)
            reply = 'Error: %s' % clip(str(exc), 300)
        send(self.conf, reply, msg.get('message_id'))

def notify(conf, event, text):
    if event in conf['notify_set'] and conf.get('token') and conf.get('chat'):
        send(conf, text)

def refresh_all(conf, prev):
    """Refresh every record; prev maps name -> last state seen, for the
    close/exit notifications."""
    for name, rec in records().items():
        try:
            st, _, _ = session_state(name, rec)
        except Fail as exc:
            log_warn('%s: %s' % (name, exc))
            continue
        was = prev.get(name, '')
        if st == 'closed' and was != 'closed':
            kept = ', kept as closed' if rec.get('closed') else ', forgotten'
            notify(conf, 'close', 'tclaude: %s was closed%s' % (name, kept))
        elif st == 'no claude' and was.startswith('running') and time.time() - (rec.get('starting') or 0) > 120:
            notify(conf, 'exit', 'tclaude: Claude exited in %s (tmux still open; /restore %s to start it)'
                   % (name, name))
        prev[name] = st
        if st.startswith('running') and rec.get('profile') == 'browser':
            try:
                if window_missing(rec):
                    log('%s: %s' % (name, open_window(name, rec)))
                prev.pop(name + '/browser', None)
            except (Fail, OSError) as exc:
                if prev.get(name + '/browser') != str(exc):
                    log_warn('%s: browser: %s' % (name, exc))
                prev[name + '/browser'] = str(exc)

def cmd_run(conf):
    lock = zn_lock(state_path('run.lock'))
    if lock is None:
        raise ZnFatal('tclaude is already running (tclaude status)')
    stop = ZnStop()
    log('tclaude v%s started' % os.environ.get('TCLAUDE_VERSION', '?'))
    restored = ''
    if conf['restore_at_boot'] == 'yes':
        try:
            restored = cmd_restore(conf, [], auto=True)
        except Fail as exc:
            log_error('Restore: %s' % exc)
        if restored:
            log(restored)
    else:
        log('restore_at_boot=no: not restoring sessions (tclaude restore)')
    bot = None
    if conf.get('token') and conf.get('chat'):
        bot = Bot(conf, stop)
        if restored:
            notify(conf, 'restore', 'tclaude restored sessions:\n' + restored)
    else:
        log('No bot token or chat configured: only restoring and tracking sessions (tclaude config)')
    prev = {}
    refresh_all(conf, prev)
    last = time.monotonic()
    while not stop.requested:
        if bot:
            bot.poll_once()
        else:
            stop.sleep(POLL)
        if time.monotonic() - last >= conf['interval_s']:
            last = time.monotonic()
            refresh_all(conf, prev)
    log('Stopped')

def split_extra(args):
    """(args before --, Claude flags after it)"""
    if '--' not in args:
        return args, []
    i = args.index('--')
    return args[:i], args[i + 1:]

def main(argv):
    if not argv:
        raise ZnFatal('No command')
    cmd, args = argv[0], argv[1:]
    conf = read_conf()
    if cmd == 'check':
        if not conf.get('token'):
            raise ZnFatal('No bot token configured')
        code, who = get_me(conf)
        print(who)
        return code
    if cmd == 'run':
        cmd_run(conf)
        return 0
    try:
        if cmd == 'add':
            args, extra = split_extra(args)
            args, profile = take_profile(args)
            if not 1 <= len(args) <= 2:
                raise Fail('Usage: tclaude add NAME [PATH] [-p PROFILE] [-- CLAUDE_FLAGS...]')
            print(cmd_add(conf, args[0], args[1] if len(args) > 1 else '', extra, profile=profile))
        elif cmd == 'rm':
            if len(args) != 1:
                raise Fail('Usage: tclaude rm NAME')
            print(cmd_rm(conf, args[0]))
        elif cmd == 'ls':
            if args:
                raise Fail('ls takes no arguments')
            print(cmd_ls(conf))
        elif cmd == 'status':
            if len(args) > 1:
                raise Fail('Usage: tclaude status [NAME]')
            print(cmd_status_one(conf, args[0]) if args else cmd_status_all(conf))
        elif cmd == 'restore':
            print(cmd_restore(conf, args))
        elif cmd == 'restart':
            print(cmd_restart(conf, args))
        elif cmd == 'history':
            print(cmd_history(conf, args))
        elif cmd == 'resume':
            args, extra = split_extra(args)
            print(cmd_resume(conf, args, extra))
        elif cmd == 'save':
            if args:
                raise Fail('save takes no arguments')
            print(cmd_save(conf))
        else:
            raise ZnFatal('Unknown command: %s' % cmd)
    except Fail as exc:
        log_error(str(exc))
        return 1
    return 0

if __name__ == '__main__':
    try:
        sys.exit(main(sys.argv[1:]))
    except ZnFatal as exc:
        log_error(str(exc))
        sys.exit(1)
    except KeyboardInterrupt:
        sys.exit(130)
ZN_PY_EOF
}

# tclaude: Claude Code sessions in tmux with Remote Control, managed from
# the command line or a Telegram bot. Sessions and the bot are handled by
# the embedded Python part (zn_py_exec); this is the command line around it
# plus settings and the systemd user service.

SERVICE=tclaude.service
DEFAULT_ARGS=
NL='
'

show_help() {
  cat <<EOF
Usage: $TOOL_NAME add NAME [PATH] [-p PROFILE] [-- CLAUDE_FLAGS...]
       $TOOL_NAME rm NAME
       $TOOL_NAME ls
       $TOOL_NAME status [NAME]
       $TOOL_NAME restore [NAME...]
       $TOOL_NAME restart [-f] NAME [-p PROFILE]
       $TOOL_NAME history [COUNT|all]
       $TOOL_NAME resume ID [-n NAME] [-p PROFILE] [-- CLAUDE_FLAGS...]
       $TOOL_NAME save
       $TOOL_NAME config [-k TOKEN] [-c CHAT] [-u IDS] [-b DIR] [-a FLAGS] [advanced]
       $TOOL_NAME start | stop

Run Claude Code in named tmux sessions with Remote Control on, so you can
carry on from claude.ai or the Claude app. Sessions come back after a
reboot, and a Telegram bot can add, remove and list them.

Sessions:
  add NAME [PATH]   Start tmux session NAME in PATH running
                    claude -n NAME --remote-control NAME, and print the
                    Remote Control link. A PATH without a leading / is
                    inside the base folder; no PATH = the base folder.
                    Flags after -- go to claude (on top of the configured ones)
                    -p browser: also a window of a shared Chromium (one
                    profile, logins shared by all browser sessions) and the
                    chrome-devtools MCP server; needs chromium and npx
  rm NAME           End Claude and the tmux session NAME
  ls                List sessions, with their Claude conversation ids
  status            Service, bot settings and sessions
  status NAME       Details of a session: folder, state, conversation,
                    Remote Control link, last prompt and reply
  restore [NAME]    Bring back sessions lost to a reboot as they were:
                    tmux + Claude (resuming the conversation), or the tmux
                    shell alone if Claude wasn't running. With NAME, also
                    starts Claude again in an open session without it
  restart NAME      Exit Claude and start it again in the same conversation,
                    with the current settings (permission mode, model,
                    effort, flags). Refused while Claude is working; -f
                    restarts it anyway. -p browser: also give the session
                    a browser, as for add
  history [COUNT]   Past conversations, newest first: id, name, folder, last
                    message, session it is open in (default 20, or 'all')
  resume ID         Open a past conversation in a new session, in its own
                    folder. The start of the id is enough. -n NAME: session
                    name (default: the old one); -p browser: as for add
  save              Save the state of every session now (the service
                    does it every 2 minutes), e.g. before a reboot

Service (systemd user service $SERVICE):
  start             Enable and (re)start it: restores sessions at boot,
                    runs the Telegram bot if one is configured
  stop              Stop and disable it; sessions keep running
  -x                Run it in the foreground

Settings:
  config            Ask for each setting (Enter keeps the current value)
  -k TOKEN          Telegram bot token from @BotFather; '-k -' reads stdin
  -c CHAT           Chat id the bot listens to and answers in
  -u IDS            Only these Telegram user ids, comma separated
                    (default, or '-u ""': anyone in the chat)
  -b DIR            Base folder (default: your home folder). From Telegram
                    only folders inside it can be opened
  -a FLAGS          More Claude flags for new sessions (default: none)

Advanced settings (config asks for them if you answer y):
  --interval TIME   Save the state of sessions every TIME (default 2m, min 10s)
  --on-close forget|keep
                    A session whose tmux session you close yourself is
                    forgotten (default), or kept as closed until rm; a
                    closed session is only brought back by restore NAME
  --restore-at-boot yes|no
                    Restore sessions when the service starts (default yes)
  --trust yes|no    Answer Claude's folder trust question (default yes)
  --link-wait TIME  How long add waits for the link (default 30s)
  --notify EVENTS   Tell the chat about: restore (default), close (a
                    session was closed), exit (Claude exited, tmux still
                    open); comma separated, or none
  --permission-mode MODE
                    Claude permission mode for new sessions: auto (default),
                    acceptEdits, manual, plan, dontAsk, bypassPermissions,
                    or default (Claude's own setting)
  --model MODEL     Claude model for new sessions (default opus; 'default'
                    leaves it to Claude's own setting)
  --effort LEVEL    Effort level: low, medium (default), high, xhigh, max,
                    or default

A session whose tmux session you close yourself is forgotten (or kept as
closed, see --on-close); only sessions lost to a reboot are restored. tclaude only touches tmux
sessions it started. Data is kept in
~/.local/$TOOL_NAME of the user running it; run it as yourself, not root.
Needs tmux, claude and python3 (3.7+).

Options:
$(zn_help_common)

Examples:
  $TOOL_NAME config -k - -c -1001234567890 -b ~/repo <token.txt
  $TOOL_NAME start
  $TOOL_NAME add api my-api
  $TOOL_NAME add scratch /tmp/x -- --model sonnet
  $TOOL_NAME status api
  $TOOL_NAME resume 445f254a -n api2 -p browser
  $TOOL_NAME restart api -p browser
  $TOOL_NAME rm api
EOF
}

data_dir() { printf '%s/.local/%s\n' "$HOME" "$TOOL_NAME"; }
conf_file() { printf '%s/conf/tclaude.conf\n' "$(data_dir)"; }
unit_file() { printf '%s/systemd/user/%s\n' "${XDG_CONFIG_HOME:-$HOME/.config}" "$SERVICE"; }

self_path() {
  readlink -f "$0" 2>/dev/null || printf '%s\n' "$0"
}

is_installed_copy() {
  _self=$(self_path)
  [ "$_self" = "${_self%/bin/*}/bin/$TOOL_NAME" ]
}

py() {
  zn_require_python
  TCLAUDE_HOME=$(data_dir) TCLAUDE_VERSION=$TOOL_VERSION
  export TCLAUDE_HOME TCLAUDE_VERSION
  zn_py_exec "$@"
}

# conf_get KEY: the saved value (empty if unset).
conf_get() {
  [ -f "$(conf_file)" ] || return 0
  sed -n "s/^$1=//p" "$(conf_file)" | head -n 1
}

conf_has() {
  [ -f "$(conf_file)" ] && grep -q "^$1=" "$(conf_file)"
}

valid_token() {
  case $1 in
    *:*:*|*:|*[!A-Za-z0-9_:-]*|[!0-9]*) return 1 ;;
    [0-9]*:*) ;;
    *) return 1 ;;
  esac
  case ${1%%:*} in *[!0-9]*) return 1 ;; esac
}

valid_chat() {
  case $1 in
    -[0-9]*|[0-9]*) case ${1#-} in *[!0-9]*) return 1 ;; esac ;;
    @?????*) case ${1#@} in *[!A-Za-z0-9_]*) return 1 ;; esac ;;
    *) return 1 ;;
  esac
}

valid_users() {
  case $1 in
    '') return 0 ;;
    *[!0-9,\ ]*) return 1 ;;
  esac
}

# norm_dir DIR: absolute path of an existing folder (~ expanded), or fail.
norm_dir() {
  # shellcheck disable=SC2088  # a literal ~ typed by the user
  case $1 in
    '~') set -- "$HOME" ;;
    '~/'*) set -- "$HOME/${1#??}" ;;
  esac
  (cd "$1" 2>/dev/null && pwd -P)
}

check_setting() {
  case $2 in *"$NL"*) die "$1 can't contain line breaks" ;; esac
  case $1 in
    token) [ -z "$2" ] || valid_token "$2" || die "Invalid bot token (expected digits:letters, as given by @BotFather)" ;;
    chat) [ -z "$2" ] || valid_chat "$2" || die "Invalid chat: $2 (a number like -1001234567890, or @channelname)" ;;
    users) valid_users "$2" || die "Invalid user ids: $2 (numbers, comma separated)" ;;
    interval)
      _s=$(seconds "$2") || die "Invalid interval: $2 (e.g. 30s, 2m)"
      [ "$_s" -ge 10 ] || die "The interval must be at least 10s"
      ;;
    link_wait) seconds "$2" >/dev/null || die "Invalid link wait: $2 (e.g. 30s, 1m)" ;;
    model)
      # Brackets (as in name[1m]) are allowed; removed first because shells
      # disagree on ] inside a bracket expression.
      _m=$(printf '%s' "$2" | tr -d '[]')
      case $_m in ''|*[!A-Za-z0-9._:@-]*) die "Invalid model: $2 (an alias like opus, a full model name, or default)" ;; esac
      ;;
    permission_mode) case $2 in acceptEdits|auto|bypassPermissions|manual|dontAsk|plan|default) ;; *) die "permission mode: auto, acceptEdits, manual, plan, dontAsk, bypassPermissions or default, not '$2'" ;; esac ;;
    effort) case $2 in low|medium|high|xhigh|max|default) ;; *) die "effort: low, medium, high, xhigh, max or default, not '$2'" ;; esac ;;
    on_close) case $2 in forget|keep) ;; *) die "on close: forget or keep, not '$2'" ;; esac ;;
    restore_at_boot|trust) case $2 in yes|no) ;; *) die "$1: yes or no, not '$2'" ;; esac ;;
    notify)
      [ "$2" = none ] && return 0
      _old_ifs=$IFS
      IFS=,
      for _e in $2; do
        case $_e in restore|close|exit) ;; *) IFS=$_old_ifs; die "notify: restore, close, exit (comma separated) or none, not '$_e'" ;; esac
      done
      IFS=$_old_ifs
      ;;
  esac
}

# seconds INTERVAL: 30, 30s, 2m, 1h -> seconds; fails if invalid.
seconds() {
  _n=${1%[smh]}
  case $_n in ''|*[!0-9]*) return 1 ;; esac
  case $1 in
    *m) echo $((_n * 60)) ;;
    *h) echo $((_n * 3600)) ;;
    *) echo "$_n" ;;
  esac
}

# adv_defaults: empty advanced settings get their defaults.
adv_defaults() {
  [ -n "$INTERVAL" ] || INTERVAL=2m
  [ -n "$ON_CLOSE" ] || ON_CLOSE=forget
  [ -n "$BOOT" ] || BOOT=yes
  [ -n "$TRUST" ] || TRUST=yes
  [ -n "$WAIT" ] || WAIT=30s
  [ -n "$NOTIFY" ] || NOTIFY=restore
  [ -n "$MODEL" ] || MODEL=opus
  [ -n "$EFFORT" ] || EFFORT=medium
  [ -n "$PERM" ] || PERM=auto
  NOTIFY=$(printf '%s' "$NOTIFY" | tr -d ' ')
}

# ask PROMPT CURRENT [secret]: prints the answer (CURRENT on Enter, empty on '-').
ask() {
  if [ -n "$3" ] && [ -n "$2" ]; then
    _shown="$(printf '%s' "$2" | cut -c1-6)...$(printf '%s' "$2" | sed 's/.*\(....\)$/\1/')"
  else
    _shown=$2
  fi
  if [ -n "$_shown" ]; then
    printf '%s [%s, - to clear]: ' "$1" "$_shown" >&2
  else
    printf '%s: ' "$1" >&2
  fi
  if [ -n "$3" ] && [ -t 0 ]; then
    stty -echo 2>/dev/null
    IFS= read -r _ans || _ans=
    stty echo 2>/dev/null
    printf '\n' >&2
  else
    IFS= read -r _ans || _ans=
  fi
  case $_ans in
    '') printf '%s\n' "$2" ;;
    -) printf '\n' ;;
    *) printf '%s\n' "$_ans" ;;
  esac
}

cmd_config() {
  zn_require_python
  TOKEN=$(conf_get token) CHAT=$(conf_get chat) USERS=$(conf_get users)
  BASE=$(conf_get base) ARGS=$(conf_get claude_args)
  conf_has claude_args || ARGS=$DEFAULT_ARGS
  [ -n "$BASE" ] || BASE=$HOME
  INTERVAL=$(conf_get interval) ON_CLOSE=$(conf_get on_close) BOOT=$(conf_get restore_at_boot)
  TRUST=$(conf_get trust) WAIT=$(conf_get link_wait) NOTIFY=$(conf_get notify)
  MODEL=$(conf_get model) EFFORT=$(conf_get effort) PERM=$(conf_get permission_mode)
  # Settings of v1.0/v1.1 kept the permission mode in the Claude flags.
  if ! conf_has permission_mode; then
    case " $ARGS " in
      *" --permission-mode "*)
        PERM=$(printf '%s\n' " $ARGS " | sed 's/.* --permission-mode \([^ ]*\) .*/\1/')
        ARGS=$(printf '%s\n' " $ARGS " | sed 's/ --permission-mode [^ ]* / /; s/^ *//; s/ *$//')
        ;;
    esac
  fi
  adv_defaults

  if [ $# -eq 0 ]; then
    [ -t 0 ] || die "No settings given and no terminal to ask on (see $TOOL_NAME -h)"
    printf 'tclaude settings, saved in %s\n' "$(conf_file)" >&2
    TOKEN=$(ask 'Telegram bot token' "$TOKEN" secret)
    check_setting token "$TOKEN"
    CHAT=$(ask 'Chat id' "$CHAT")
    check_setting chat "$CHAT"
    USERS=$(ask 'Allowed user ids, comma separated (empty: anyone in the chat)' "$USERS")
    check_setting users "$USERS"
    BASE=$(ask 'Base folder' "$BASE")
    [ -n "$BASE" ] || BASE=$HOME
    ARGS=$(ask 'More Claude flags for new sessions (empty: none)' "$ARGS")
    printf 'Advanced settings? [y/N] ' >&2
    IFS= read -r _adv || _adv=
    case $_adv in
      y|Y|yes|YES)
        INTERVAL=$(ask 'Save the state of sessions every (e.g. 30s, 2m)' "$INTERVAL")
        check_setting interval "${INTERVAL:-2m}"
        ON_CLOSE=$(ask 'A session you close yourself: forget, or keep (as closed, until rm)' "$ON_CLOSE")
        check_setting on_close "${ON_CLOSE:-forget}"
        BOOT=$(ask 'Restore sessions at boot (yes/no)' "$BOOT")
        check_setting restore_at_boot "${BOOT:-yes}"
        TRUST=$(ask "Answer Claude's folder trust question with yes (yes/no)" "$TRUST")
        check_setting trust "${TRUST:-yes}"
        WAIT=$(ask 'Wait for the Remote Control link up to (e.g. 30s)' "$WAIT")
        check_setting link_wait "${WAIT:-30s}"
        NOTIFY=$(ask 'Tell the chat about: restore, close, exit (comma separated, or none)' "$NOTIFY")
        check_setting notify "${NOTIFY:-restore}"
        PERM=$(ask 'Permission mode: auto, acceptEdits, manual, plan, dontAsk, bypassPermissions, or default' "$PERM")
        check_setting permission_mode "${PERM:-auto}"
        MODEL=$(ask "Claude model for new sessions (opus, sonnet, fable, a full name, or default)" "$MODEL")
        check_setting model "${MODEL:-opus}"
        EFFORT=$(ask 'Effort level (low, medium, high, xhigh, max, or default)' "$EFFORT")
        check_setting effort "${EFFORT:-medium}"
        adv_defaults
        ;;
    esac
  fi
  while [ $# -gt 0 ]; do
    case $1 in
      -k|-c|-u|-b|-a)
        [ $# -ge 2 ] || die "$1 needs a value"
        case $1 in
          -k) TOKEN=$2 ;;
          -c) CHAT=$2 ;;
          -u) USERS=$2 ;;
          -b) BASE=$2 ;;
          -a) ARGS=$2 ;;
        esac
        shift 2
        ;;
      --interval|--on-close|--restore-at-boot|--trust|--link-wait|--notify|--model|--effort|--permission-mode)
        [ $# -ge 2 ] || die "$1 needs a value"
        case $1 in
          --interval) INTERVAL=$2 ;;
          --on-close) ON_CLOSE=$2 ;;
          --restore-at-boot) BOOT=$2 ;;
          --trust) TRUST=$2 ;;
          --link-wait) WAIT=$2 ;;
          --notify) NOTIFY=$2 ;;
          --model) MODEL=$2 ;;
          --effort) EFFORT=$2 ;;
          --permission-mode) PERM=$2 ;;
        esac
        shift 2
        ;;
      *) die "Unknown option: $1 (see $TOOL_NAME -h)" ;;
    esac
  done
  adv_defaults
  check_setting interval "$INTERVAL"
  check_setting on_close "$ON_CLOSE"
  check_setting restore_at_boot "$BOOT"
  check_setting trust "$TRUST"
  check_setting link_wait "$WAIT"
  check_setting notify "$NOTIFY"
  check_setting model "$MODEL"
  check_setting effort "$EFFORT"
  check_setting permission_mode "$PERM"
  if [ "$TOKEN" = - ]; then
    IFS= read -r TOKEN || [ -n "$TOKEN" ] || die "-k -: no token on stdin"
  fi
  TOKEN=$(printf '%s' "$TOKEN" | tr -d ' \r\t')
  USERS=$(printf '%s' "$USERS" | tr -d ' ')
  for _k in token chat users base claude_args; do
    case $_k in
      token) _v=$TOKEN ;; chat) _v=$CHAT ;; users) _v=$USERS ;; base) _v=$BASE ;; claude_args) _v=$ARGS ;;
    esac
    check_setting "$_k" "$_v"
  done
  _b=$(norm_dir "${BASE:-$HOME}") || die "Base folder not found: $BASE"
  BASE=$_b
  if [ -n "$TOKEN" ] && [ -z "$CHAT" ]; then
    log_warn "A bot token without a chat id: the bot won't run until you set one (-c CHAT)"
  fi

  _dir=$(data_dir)/conf
  _conf=$(conf_file)
  # The token is a secret: folders 700, file 600.
  mkdir -p "$_dir" "$(data_dir)/state" || die "Could not create $_dir"
  chmod 700 "$(data_dir)" "$_dir" "$(data_dir)/state" || die "Could not set permissions on $(data_dir)"
  (
    umask 077
    {
      printf '# tclaude settings. Change them with: %s config\n' "$TOOL_NAME"
      printf 'token=%s\nchat=%s\nusers=%s\nbase=%s\nclaude_args=%s\n' \
        "$TOKEN" "$CHAT" "$USERS" "$BASE" "$ARGS"
      printf '# Advanced\ninterval=%s\non_close=%s\nrestore_at_boot=%s\ntrust=%s\nlink_wait=%s\nnotify=%s\n' \
        "$INTERVAL" "$ON_CLOSE" "$BOOT" "$TRUST" "$WAIT" "$NOTIFY"
      printf 'permission_mode=%s\nmodel=%s\neffort=%s\n' "$PERM" "$MODEL" "$EFFORT"
    } >"$_conf.new" && chmod 600 "$_conf.new"
  ) || die "Could not write $_conf"

  if [ -n "$TOKEN" ]; then
    # Check the new token before it replaces the old one.
    _who=$(py_check_new "$_conf.new") && _rc=0 || _rc=$?
    case $_rc in
      0) log "Bot: @$_who" ;;
      2) rm -f "$_conf.new"; die "Telegram rejected the bot token ($_who); nothing was saved" ;;
      *) log_warn "Could not check the bot token with Telegram (${_who:-no answer}); saved anyway" ;;
    esac
  fi
  mv -f "$_conf.new" "$_conf" || die "Could not write $_conf"
  log "Saved $_conf"

  if command -v systemctl >/dev/null 2>&1 && systemctl --user is-active -q "$SERVICE" 2>/dev/null; then
    systemctl --user restart "$SERVICE" || die "Could not restart $SERVICE"
    log "Restarted $SERVICE with the new settings"
  else
    log "Start the service (bot + restore at boot) with: $TOOL_NAME start"
  fi
}

# py_check_new CONF: getMe with the token in CONF (a not yet saved copy).
py_check_new() {
  _tmp_home=$(mktemp -d) || return 1
  if ! { mkdir -p "$_tmp_home/conf" && cp "$1" "$_tmp_home/conf/tclaude.conf"; }; then
    rm -rf "$_tmp_home"
    return 1
  fi
  (TCLAUDE_HOME=$_tmp_home && export TCLAUDE_HOME && zn_py_exec check 2>/dev/null)
  _r=$?
  rm -rf "$_tmp_home"
  return $_r
}

require_systemd() {
  command -v systemctl >/dev/null 2>&1 || die "systemctl not found: the service needs systemd (use -x to run in the foreground)"
  systemctl --user show-environment >/dev/null 2>&1 \
    || die "No systemd user session (log in directly or over ssh, not with su)"
}

cmd_start() {
  [ $# -eq 0 ] || die "start takes no arguments"
  require_systemd
  is_installed_copy || die "The service must run an installed $TOOL_NAME, not $(self_path) (install it first, see $TOOL_NAME -h)"
  zn_require_python
  command -v tmux >/dev/null 2>&1 || die "tmux not found, install it first"
  command -v claude >/dev/null 2>&1 || log_warn "claude is not in your PATH; sessions can't start until it is"
  _self=$(self_path)
  case $_self in
    *[!A-Za-z0-9/_.,:@+=~-]*) die "Can't run from $_self in a systemd unit (spaces or special characters in the path)" ;;
  esac
  case $PATH in
    *[\"\\%]*|*"$NL"*) die "Your PATH contains quotes, backslashes, % or line breaks; the service can't use it" ;;
  esac
  [ -n "$(conf_get token)" ] || log_warn "No bot token set: the service only restores sessions ($TOOL_NAME config to add one)"

  _unit=$(unit_file)
  mkdir -p "${_unit%/*}" || die "Could not create ${_unit%/*}"
  # PATH: the service starts claude (and maybe the tmux server); give it the
  # same PATH as this shell, so it finds the same claude.
  cat >"$_unit.new" <<EOF || die "Could not write $_unit"
# Managed by tclaude. Do not edit by hand; rewritten by: $TOOL_NAME start
[Unit]
Description=tclaude: Claude Code sessions in tmux, Telegram bot
After=network-online.target
StartLimitIntervalSec=0

[Service]
Type=simple
ExecStart=$_self -x
Environment="PATH=$PATH"
Restart=always
RestartSec=10
# The tmux server, and the Claude sessions in it, may be started by this
# service: stopping or restarting it only ends tclaude itself.
KillMode=process

[Install]
WantedBy=default.target
EOF
  { chmod 644 "$_unit.new" && mv -f "$_unit.new" "$_unit"; } || die "Could not write $_unit"
  systemctl --user daemon-reload || die "systemctl --user daemon-reload failed"
  systemctl --user enable -q "$SERVICE" || die "Could not enable $SERVICE"
  systemctl --user restart "$SERVICE" || die "Could not start $SERVICE (see: journalctl --user -u $SERVICE)"
  sleep 1
  systemctl --user is-active -q "$SERVICE" \
    || die "$SERVICE stopped right after starting, see: journalctl --user -u $SERVICE"
  log "Started $SERVICE"
  log "Log: journalctl --user -u $SERVICE"
  _linger=$(loginctl show-user "$(id -un)" -p Linger --value 2>/dev/null || true)
  if [ "$_linger" != yes ]; then
    log_warn "User services stop when you log out and don't start at boot. To keep tclaude running:"
    log_warn "  sudo loginctl enable-linger $(id -un)"
  fi
}

cmd_stop() {
  [ $# -eq 0 ] || die "stop takes no arguments"
  require_systemd
  systemctl --user disable -q --now "$SERVICE" 2>/dev/null \
    || systemctl --user stop "$SERVICE" 2>/dev/null || true
  if systemctl --user is-active -q "$SERVICE" 2>/dev/null; then
    die "Could not stop $SERVICE"
  fi
  log "Stopped $SERVICE (sessions keep running; '$TOOL_NAME start' to start it again)"
}

service_line() {
  if ! command -v systemctl >/dev/null 2>&1 || ! systemctl --user show-environment >/dev/null 2>&1; then
    printf 'Service:      unknown (no systemd user session)\n'
    return 0
  fi
  if [ ! -f "$(unit_file)" ]; then
    printf 'Service:      not set up (%s start)\n' "$TOOL_NAME"
    return 0
  fi
  _st=$(systemctl --user show -p ActiveState --value "$SERVICE" 2>/dev/null)
  _sub=$(systemctl --user show -p SubState --value "$SERVICE" 2>/dev/null)
  _en=$(systemctl --user is-enabled "$SERVICE" 2>/dev/null)
  _pid=$(systemctl --user show -p MainPID --value "$SERVICE" 2>/dev/null)
  _since=$(systemctl --user show -p ActiveEnterTimestamp --value "$SERVICE" 2>/dev/null)
  printf 'Service:      %s (%s), %s' "${_st:-unknown}" "${_sub:--}" "${_en:-unknown}"
  if [ "$_st" = active ]; then
    printf ', pid %s, since %s' "$_pid" "$_since"
  fi
  printf '\n'
}

cmd_status() {
  if [ $# -eq 0 ]; then
    service_line
    py status
  else
    py status "$@"
  fi
}

cmd_exec() {
  [ $# -eq 0 ] || die "-x takes no arguments"
  command -v tmux >/dev/null 2>&1 || die "tmux not found, install it first"
  py run
}

# After -U: a running service still runs the old code until restarted.
tool_post_update() {
  if is_root; then
    log_warn "Each user running the tclaude service: run '$TOOL_NAME start' to restart it on v$TOOL_VERSION"
    return 0
  fi
  if command -v systemctl >/dev/null 2>&1 && systemctl --user is-active -q "$SERVICE" 2>/dev/null; then
    systemctl --user restart "$SERVICE" || return 1
    log "Restarted $SERVICE"
  fi
}

main() {
  zn_common_opt "$@"
  case $1 in
    ''|add|rm|ls|status|restore|restart|history|resume|save|config|start|stop|-x) ;;
    *) die "Unknown command: $1 (see $TOOL_NAME -h)" ;;
  esac
  if [ -z "$1" ]; then
    show_help >&2
    exit 1
  fi
  is_root && die "Run $TOOL_NAME as the user who owns the Claude sessions, not as root (root only installs and updates it)"
  _cmd=$1
  shift
  case $_cmd in
    add)
      [ $# -ge 1 ] || die "Usage: $TOOL_NAME add NAME [PATH] [-p PROFILE] [-- CLAUDE_FLAGS...]"
      py add "$@"
      ;;
    rm) py rm "$@" ;;
    ls) py ls "$@" ;;
    restore) py restore "$@" ;;
    restart) py restart "$@" ;;
    history) py history "$@" ;;
    resume) py resume "$@" ;;
    save) py save "$@" ;;
    status) cmd_status "$@" ;;
    config) cmd_config "$@" ;;
    start) cmd_start "$@" ;;
    stop) cmd_stop "$@" ;;
    -x) cmd_exec "$@" ;;
  esac
}

main "$@"
