#!/bin/sh
# SPDX-License-Identifier: MIT

# Installs the newest wpctrl for this system (macOS or Linux, amd64 or arm64):
#   curl -fsSL https://raw.githubusercontent.com/syk/watchpost-releases/main/install.sh | sh
# It downloads wpctrl from the newest wpctrl-vX.Y.Z release, checks it against the
# release's SHA256SUMS and puts it into ~/.local/bin, or $WPCTRL_INSTALL_DIR. Later
# "wpctrl update" updates it in place. Needs no root, unless that directory does.
set -eu

repo=${WPCTRL_RELEASES_REPO:-syk/watchpost-releases}
dir=${WPCTRL_INSTALL_DIR:-$HOME/.local/bin}
api=${WPCTRL_GITHUB_API:-https://api.github.com}
dl=${WPCTRL_GITHUB_DOWNLOAD:-https://github.com}

die() {
	echo "install.sh: $*" >&2
	exit 1
}

command -v curl >/dev/null 2>&1 || die "curl is missing"

case $(uname -s) in
Darwin) os=darwin ;;
Linux) os=linux ;;
*) die "$(uname -s) is not supported here; on Windows download wpctrl-windows-amd64.exe from https://github.com/$repo/releases" ;;
esac
case $(uname -m) in
x86_64 | amd64) arch=amd64 ;;
arm64 | aarch64) arch=arm64 ;;
*) die "no wpctrl build for $(uname -m)" ;;
esac
bin=wpctrl-$os-$arch

if command -v sha256sum >/dev/null 2>&1; then
	sha256() { sha256sum "$1" | cut -d' ' -f1; }
elif command -v shasum >/dev/null 2>&1; then
	sha256() { shasum -a 256 "$1" | cut -d' ' -f1; }
else
	die "neither sha256sum nor shasum found to check the download"
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT INT TERM

# The highest wpctrl-vX.Y.Z, not the first listed: GitHub sorts releases with the same
# created_at by tag name as text (wpctrl-v1.9.1 before wpctrl-v1.10.0).
curl -fsSL -H 'Accept: application/vnd.github+json' "$api/repos/$repo/releases?per_page=100" -o "$tmp/releases.json" ||
	die "can't list the releases of github.com/$repo"
tag=$(grep -o '"tag_name": *"wpctrl-v[0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*"' "$tmp/releases.json" |
	sed 's/.*"wpctrl-v\([^"]*\)"/\1/' | sort -t. -k1,1n -k2,2n -k3,3n | tail -n 1 | sed 's/^/wpctrl-v/')
[ -n "$tag" ] || die "no wpctrl release in github.com/$repo yet"

echo "Downloading $bin ${tag#wpctrl-} from github.com/$repo"
curl -fsSL "$dl/$repo/releases/download/$tag/$bin" -o "$tmp/wpctrl" || die "download of $bin failed"
curl -fsSL "$dl/$repo/releases/download/$tag/SHA256SUMS" -o "$tmp/SHA256SUMS" || die "download of SHA256SUMS failed"
want=$(awk -v n="$bin" '$2 == n || $2 == "*" n { print $1; exit }' "$tmp/SHA256SUMS")
[ -n "$want" ] || die "SHA256SUMS of $tag has no checksum for $bin"
[ "$(sha256 "$tmp/wpctrl")" = "$want" ] || die "$bin doesn't match its checksum, not installed"
chmod 755 "$tmp/wpctrl"

mkdir -p "$dir" || die "can't create $dir"
# Copy next to the target, then rename: atomic, also over a running wpctrl.
cp "$tmp/wpctrl" "$dir/.wpctrl-new" || die "can't write to $dir (set WPCTRL_INSTALL_DIR to another directory)"
mv -f "$dir/.wpctrl-new" "$dir/wpctrl"
echo "Installed $("$dir/wpctrl" --version) to $dir/wpctrl"

case ":$PATH:" in
*":$dir:"*) ;;
*)
	case ${SHELL:-} in
	*/zsh) rc=$HOME/.zshrc ;;
	*/bash) rc=$HOME/.bashrc ;;
	*) rc='your shell profile' ;;
	esac
	echo
	echo "$dir is not in your PATH. Add this line to $rc and open a new terminal:"
	echo "  export PATH=\"$dir:\$PATH\""
	;;
esac
