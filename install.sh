#!/bin/sh
# Krufter — Linux installer (#590 / JS13.2).
#
#   curl -fsSL https://raw.githubusercontent.com/KrufterApps/krufter-releases/main/install.sh | sh
#
# That URL carries neither a version nor a file name: publishing a release never
# changes what a visitor types. The script reads `latest.json` from the public
# mirror — the same source of truth as the application and the showcase — picks
# the package built for this distribution, **verifies its sha256** against the
# manifest, and only then installs it (or prints the exact command to run).
#
# The manifest itself is trusted only once `latest.json.asc`, published next to
# it, verifies against the release signing key embedded below — the key the
# desktop application ships with (#950). Trust comes from this script, never
# from the mirror that serves the files: a mirror that publishes another
# manifest cannot sign it (#1380).
#
# This file is the source; the release job copies it to `main` of the public
# mirror, which never holds anything else (installers only).
#
# POSIX sh, no bashisms, no `jq`: the manifest is flattened and read with `sed`.
# `gpg` is required: without it, nothing is downloaded beyond the manifest.
# Messages are English — a shell is not website chrome.
set -eu

MANIFEST_URL="${KRUFTER_RELEASE_MANIFEST_URL:-https://raw.githubusercontent.com/KrufterApps/krufter-releases/main/latest.json}"
RELEASES_URL='https://github.com/KrufterApps/krufter-releases/releases'
DRY_RUN=0

say() { printf '%s\n' "$*"; }
fail() { printf '✗ %s\n' "$*" >&2; exit 1; }

usage() {
  cat <<'TEXT'
Krufter installer — installs the latest published release on Linux.

Usage: install.sh [--dry-run] [--help]

  --dry-run   resolve the package of the latest release and verify its sha256,
              then stop and print what would be installed (nothing is installed)
  --help      this text

Environment:
  KRUFTER_RELEASE_MANIFEST_URL   manifest to read (default: the public mirror).
                                 Handy to check a local manifest.
  KRUFTER_PKG_MANAGER            force the package manager instead of detecting
                                 it: `apt-get`, `dnf` or `yum`.
  KRUFTER_RELEASE_SIGNING_KEY    armored public key file to trust instead of
                                 the embedded release key (tests only).

The manifest must carry a valid GPG signature (`latest.json.asc`) from the
Krufter release key, fingerprint 20D3 FF90 D31C B1BF 8944 2E30 3CB6 44EB 146C EAD1.
The package is then downloaded from the public mirror and its sha256 is
compared with the signed manifest before anything is installed. Nothing runs as root without saying
so, and `--dry-run` shows everything without touching the system.
TEXT
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --dry-run) DRY_RUN=1 ;;
    -h | --help)
      usage
      exit 0
      ;;
    *) fail "unknown option: $1 (try --help)" ;;
  esac
  shift
done

# --- what are we running on? -------------------------------------------------

os="$(uname -s)"
if [ "$os" != 'Linux' ]; then
  fail "this installer is for Linux (found $os) — packages for your system: $RELEASES_URL"
fi

arch="$(uname -m)"
case "$arch" in
  x86_64 | amd64) ;;
  *)
    # The published .deb name (`krufter_app-0.10.0-linux.deb`) carries no
    # architecture, so a non-x86_64 machine cannot be matched against the
    # manifest: refuse rather than install a package built for another one.
    fail "no installer for your architecture ($arch) — published packages target x86_64: $RELEASES_URL"
    ;;
esac

if [ -n "${KRUFTER_PKG_MANAGER:-}" ]; then
  pm="$KRUFTER_PKG_MANAGER"
elif command -v dnf >/dev/null 2>&1; then
  pm='dnf'
elif command -v yum >/dev/null 2>&1; then
  pm='yum'
elif command -v apt-get >/dev/null 2>&1; then
  pm='apt-get'
else
  fail "no supported package manager (apt-get, dnf or yum) — download the package yourself: $RELEASES_URL"
fi

case "$pm" in
  apt-get) asset_key='linux_deb' ;;
  dnf | yum) asset_key='linux_rpm' ;;
  *) fail "unsupported package manager: $pm (apt-get, dnf or yum)" ;;
esac

# Krufter release signing key — same key as `update_signing_key.dart` (#950).
# Fingerprint 20D3FF90D31CB1BF89442E303CB644EB146CEAD1, expires 2028-10-20.
release_key() {
  cat <<'KEY'
-----BEGIN PGP PUBLIC KEY BLOCK-----
Comment: 20D3 FF90 D31C B1BF 8944  2E30 3CB6 44EB 146C EAD1
Comment: Krufter <admin@krufter.dev>

xsFNBGrZHdwBEADUlAkdQneYrLdykIx2BFkOq7SaOFnKV3jvxIeNrJMmXJE45SY3
mJKaymFHnYJu0xb77zlxclCcdRYLTzSvuDc3vehZ1iS4q9yRoW3aSJsGgecmYHte
8v2CJPtFYP5AvbSQg3bndm2oNHahvEzzyd4ZorumGiBdqEdILbwqBghhIo4qO6YR
gEoyR5rarq0aorSCCrEP3XHIvGAIHBLOxcOeL7aS7vRWfcP6W/YeS08VotIZtj/O
4d5yqTjrjIKoJR0y+F4FbH7NTzZen0Y5qRByhrWxE/OKI3PmsxVJtFP1XU2k7p05
y4V2/DRChcsebS0+O6vWIz2GC7hR97VB+LDUx8SS1ZXqy0RW+cqt6FU7IET4aEiL
e8tGy4398Xt8gk3d3BkhhfHISVqsa7XQFfSugmTJnD0SRrhv50rda1HZg02MT8dg
+8D/GhTLC2eChMlWJr6TE0FZYJLIn2118j7OiPxDh5B0/DlfsGPV+doSwXyqP8jg
pVOATRjON/sgaNnl5ayEsbrY97bdBiSD/PuZawQraITyd65yqIjG8kWPkV9GZWlj
7c04NETNEUlfNKfAq5rQPPzuUDnv+fTCDBhRV9M4BaIoFMexXaouDiwo92OP+Tcc
h7cgI/0SrMw8ZlkxTT9Z8DFQlYf7Ig7S/cZJCO34F+2YrK25Jt1xGiCLEwARAQAB
zRtLcnVmdGVyIDxhZG1pbkBrcnVmdGVyLmRldj7CwZUEEwEKAD8WIQQg0/+Q0xyx
v4lELjA8tkTrFGzq0QUCatkd3AMbLwQFCQPCZwAFCwkIBwIGFQoJCAsCBBYCAwEC
HgECF4AACgkQPLZE6xRs6tFdHRAArB8Ds/LSw8jHjoCulo6k9m1mmlOtNljKLGkz
v1TvBBLIBRBKZLDze4U6J/rAdAc7yhnhGeVNNRgUClzrmOmTTqk8tObUpvKrcGza
MSofb5G8bwrAyu70SDhSSofSI3zw6C9tL8F/lzvfz1va99hxHEaeFBvNK6t1JnhB
CVDTkGp6Y7+TW7KWt3sgvxVpz3IbEz2PF312gUphsyMenvc9PpQ330dQ4EIy/esl
pIOO3pcCuRz5ifaeLp9zwn4SUqRVzDNzCu49DnIXKzG4oB0Kv8czlsmh+KNj/TAX
UPicJUPF7I8uldyS/SYmU2D6VojBnqtla1b/5A3nQiYyTp9DavnA6yjLd3H5rjME
EYwh+QWqu3yjLFginBlS5YIR7f3nyw1efDbb8OFQvw7PjEEWpsSOcBdhPbVn6jYT
Y55yMj/B4/Je1aOqMkfwGsy2tNvTKEEAuT8JK04tsdfBhNGm4/u3Ie/vQTCLo4Eq
5NxR2koQ6OTFHNCwpzA4CjSwEP+t2i/yOezUZiyhBzZk/6JNTie4Tqt7uNx5BIHs
SBcvkNCNRtszzCjWNqvPFux3cPMW8ZxWxZvkG15s1m8GK9MBdBvS/+djAnQo1YNu
PIT7V6WG5pDABkRblt4xDy0seP22SMCHBWuVdqZ1+6zHCs6FbdOqSkyuq/XvYt5D
T1q/nnk=
=MgaM
-----END PGP PUBLIC KEY BLOCK-----
KEY
}

tmp=''
keep_tmp=0
cleanup() {
  if [ "$keep_tmp" = 0 ] && [ -n "$tmp" ]; then
    rm -rf "$tmp"
  fi
}
trap cleanup EXIT INT TERM

fetch() { # $1 = url, $2 = destination file
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL "$1" -o "$2"
  elif command -v wget >/dev/null 2>&1; then
    wget -qO "$2" "$1"
  else
    fail 'neither curl nor wget is available'
  fi
}

# --- the latest release, as the mirror publishes it -------------------------

tmp="$(mktemp -d)"
say "→ release manifest: $MANIFEST_URL"
fetch "$MANIFEST_URL" "$tmp/latest.json" || fail "could not download the manifest: $MANIFEST_URL"

# --- is it the manifest the release job signed? (#1380) ---------------------

command -v gpg >/dev/null 2>&1 ||
  fail 'gpg is required to verify the signature of the release manifest — install gnupg, then retry'
fetch "$MANIFEST_URL.asc" "$tmp/latest.json.asc" ||
  fail "no signature for the manifest ($MANIFEST_URL.asc) — refusing an unsigned manifest"

# A keyring of its own, holding the trusted key alone: the user's keys and
# trust settings play no part, and a good signature can only come from it.
mkdir -m 700 "$tmp/gnupg"
if [ -n "${KRUFTER_RELEASE_SIGNING_KEY:-}" ]; then
  cat "$KRUFTER_RELEASE_SIGNING_KEY" >"$tmp/release-key.asc"
else
  release_key >"$tmp/release-key.asc"
fi
gpg --homedir "$tmp/gnupg" --batch --quiet --import "$tmp/release-key.asc" 2>/dev/null ||
  fail 'could not load the release signing key into a temporary keyring'

# GOODSIG and VALIDSIG together: a good signature, by a key neither expired nor
# revoked (those report EXPKEYSIG / REVKEYSIG instead of GOODSIG).
gpg_status="$(gpg --homedir "$tmp/gnupg" --batch --status-fd 1 \
  --verify "$tmp/latest.json.asc" "$tmp/latest.json" 2>/dev/null)" ||
  fail 'the manifest signature does not verify against the Krufter release key — refusing it'
case "$gpg_status" in
  *'[GNUPG:] GOODSIG '*) ;;
  *) fail 'the manifest signature is not a good signature of the Krufter release key — refusing it' ;;
esac
case "$gpg_status" in
  *'[GNUPG:] VALIDSIG '*) ;;
  *) fail 'the manifest signature is not valid (expired or revoked key?) — refusing it' ;;
esac
say '✓ manifest signature verified against the Krufter release key'

flat="$(tr -d '\n\r' <"$tmp/latest.json")"
field() { # $1 = key, $2 = field name — from the *first* value of that name
  printf '%s' "$flat" | sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*{[^}]*\"$2\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p"
}
published() { # $1 = key — non-empty when the manifest advertises it
  printf '%s' "$flat" | sed -n "s/.*\"$1\"[[:space:]]*:[[:space:]]*{[^}]*}.*/yes/p"
}

version="$(printf '%s' "$flat" | sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')"
say "→ latest release: ${version:-unknown}"

if [ -z "$(published "$asset_key")" ]; then
  fail "no Linux package published for this distribution yet ($asset_key) — see $RELEASES_URL"
fi

name="$(field "$asset_key" name)"
url="$(field "$asset_key" url)"
expected="$(field "$asset_key" sha256)"
if [ -z "$name" ] || [ -z "$url" ] || [ -z "$expected" ]; then
  fail "incomplete manifest entry for $asset_key (name, url and sha256 are required)"
fi

# --- download, verify, and only then touch the system ------------------------

say "→ $name"
fetch "$url" "$tmp/$name" || fail "could not download the package: $url"

if command -v sha256sum >/dev/null 2>&1; then
  actual="$(sha256sum "$tmp/$name")"
elif command -v shasum >/dev/null 2>&1; then
  actual="$(shasum -a 256 "$tmp/$name")"
else
  fail 'no sha256 tool (sha256sum or shasum) — refusing to install something unverified'
fi
actual="${actual%% *}"
[ "$actual" = "$expected" ] || fail "sha256 mismatch for $name: expected $expected, got $actual"
say "✓ sha256 $actual verified against the manifest"

install_cmd() { # $1 = package path
  case "$pm" in
    apt-get) printf 'apt-get install -y %s' "$1" ;;
    *) printf '%s install -y %s' "$pm" "$1" ;;
  esac
}

if [ "$DRY_RUN" = 1 ]; then
  say ''
  say 'dry run — nothing was installed. It would run:'
  say "  sudo $(install_cmd "$tmp/$name")"
  say '  (the verified file lives in a temporary directory, removed on exit)'
  exit 0
fi

if [ "$(id -u)" = 0 ]; then
  say "→ installing $name"
  "$pm" install -y "$tmp/$name" || fail "installation failed — retry it yourself: $(install_cmd "$tmp/$name")"
elif command -v sudo >/dev/null 2>&1; then
  say "→ installing $name (with sudo)"
  sudo "$pm" install -y "$tmp/$name" || fail "installation failed — retry it yourself: sudo $(install_cmd "$tmp/$name")"
else
  # Verified, and kept: the printed command has to stay runnable.
  keep_tmp=1
  say '→ no sudo available here: the package is downloaded and verified, install it as root with'
  say "  $(install_cmd "$tmp/$name")"
  say '  (or open it with your desktop package installer)'
  exit 0
fi

say "✓ Krufter $version installed — release notes: ${RELEASES_URL}/tag/v$version"
