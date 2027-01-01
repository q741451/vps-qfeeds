#!/bin/sh
# Minimal VPS package installer & updater for vps-qfeeds.
# Pure POSIX /bin/sh. Fixed layout:
#   /root/subapp/usr/sbin/   executables (atomic overwrite on upgrade)
#   /root/subapp/etc/        configs (never overwritten if present)
#   /etc/systemd/system/     systemd units (never overwritten if present)
set -eu

BASE_URL="${QFEEDS_BASE_URL:-__FEED_BASE_URL__}"
BIN_DIR="/root/subapp/usr/sbin"
ETC_DIR="/root/subapp/etc"
STATE_DIR="/root/subapp/.installed"
UNIT_DIR="/etc/systemd/system"
MODE="install"; PRESET=""; CONFIG_SRC=""; DRY_RUN=0

usage() {
	cat <<'EOF'
Usage:
  curl -fsSL __FEED_BASE_URL__/install.sh | sh -s -- -p <preset>      (e.g. ALL)
  curl -fsSL __FEED_BASE_URL__/install.sh | sh -s -- -c <config|url>
  curl -fsSL __FEED_BASE_URL__/install.sh | sh -s -- --upgrade
Options: --dry-run
EOF
}

fetch() {
	if command -v curl >/dev/null 2>&1; then curl -fsSL "$1" -o "$2"
	elif command -v wget >/dev/null 2>&1; then wget -qO "$2" "$1"
	else echo "ERROR: curl or wget is required" >&2; exit 1; fi
}

while [ $# -gt 0 ]; do
	case "$1" in
		--upgrade)   MODE="upgrade"; shift ;;
		-p|--preset) PRESET="$2"; shift 2 ;;
		-c|--config) CONFIG_SRC="$2"; shift 2 ;;
		--dry-run)   DRY_RUN=1; shift ;;
		-h|--help)   usage; exit 0 ;;
		*) echo "ERROR: unknown argument: $1" >&2; usage >&2; exit 1 ;;
	esac
done

case "$BASE_URL" in
	__*|'') echo "ERROR: BASE_URL not set; pass QFEEDS_BASE_URL=https://... or use CI-published install.sh" >&2; exit 1 ;;
esac

case "$(uname -m)" in
	x86_64|amd64)  ARCH="x86_64" ;;
	aarch64|arm64) ARCH="aarch64" ;;
	*) echo "ERROR: unsupported arch: $(uname -m)" >&2; exit 1 ;;
esac

TMP_DIR="$(mktemp -d /tmp/vps-qfeeds.XXXXXX)"
trap 'rm -rf "$TMP_DIR"' EXIT

PKGS=""
if [ "$MODE" = "upgrade" ]; then
	if [ -d "$STATE_DIR" ]; then
		for f in "$STATE_DIR"/*; do
			[ -f "$f" ] || continue
			p="$(basename "$f")"
			PKGS="${PKGS:+$PKGS }$p"
		done
	fi
	if [ -z "$PKGS" ]; then
		echo "==> No installed vps-qfeeds packages found in $STATE_DIR."
		exit 0
	fi
else
	if [ -n "$PRESET" ]; then
		CFG="$TMP_DIR/$PRESET"
		fetch "${BASE_URL}/profiles/${PRESET}" "$CFG"
	elif [ -n "$CONFIG_SRC" ]; then
		case "$CONFIG_SRC" in
			http://*|https://*) CFG="$TMP_DIR/config"; fetch "$CONFIG_SRC" "$CFG" ;;
			*) CFG="$CONFIG_SRC" ;;
		esac
	else
		echo "ERROR: specify -p <preset>, -c <config>, or --upgrade" >&2
		usage >&2; exit 1
	fi
	. "$CFG"
	if [ -z "$PKGS" ]; then
		echo "ERROR: PKGS is empty in config" >&2; exit 1
	fi
fi

echo "==> arch=$ARCH mode=$MODE pkgs=$PKGS"
[ "$DRY_RUN" -eq 1 ] || mkdir -p "$BIN_DIR" "$ETC_DIR" "$STATE_DIR"

UPDATED=""
UNIT_ADDED=0

install_pkg() {
	pkg="$1"
	sha_url="${BASE_URL}/pkg/${ARCH}/${pkg}.tar.gz.sha256"
	tgz_url="${BASE_URL}/pkg/${ARCH}/${pkg}.tar.gz"
	fetch "$sha_url" "$TMP_DIR/${pkg}.sha256"
	remote_sha="$(awk '{print $1}' "$TMP_DIR/${pkg}.sha256")"
	[ -n "$remote_sha" ] || { echo "ERROR: empty sha256 for $pkg" >&2; exit 1; }

	local_sha=""
	[ -f "$STATE_DIR/$pkg" ] && local_sha="$(awk '{print $1}' "$STATE_DIR/$pkg")"
	if [ "$local_sha" = "$remote_sha" ]; then
		echo "  [=] $pkg (up to date)"
		return 0
	fi

	if [ "$DRY_RUN" -eq 1 ]; then
		echo "  [dry-run] would install/update $pkg ($remote_sha)"
		return 0
	fi

	echo "  [+] $pkg: downloading..."
	fetch "$tgz_url" "$TMP_DIR/${pkg}.tar.gz"
	actual_sha="$(sha256sum "$TMP_DIR/${pkg}.tar.gz" | awk '{print $1}')"
	if [ "$actual_sha" != "$remote_sha" ]; then
		echo "ERROR: sha256 mismatch for $pkg (got $actual_sha, expected $remote_sha)" >&2
		exit 1
	fi

	ex="$TMP_DIR/extract/$pkg"
	mkdir -p "$ex"
	tar -xzf "$TMP_DIR/${pkg}.tar.gz" -C "$ex"

	if [ -d "$ex/bin" ]; then
		for f in "$ex/bin"/*; do
			[ -e "$f" ] || continue
			name="$(basename "$f")"
			cp -p "$f" "$BIN_DIR/${name}.new"
			mv -f "$BIN_DIR/${name}.new" "$BIN_DIR/$name"
		done
	fi

	if [ -d "$ex/etc" ]; then
		for f in "$ex/etc"/*; do
			[ -e "$f" ] || continue
			name="$(basename "$f")"
			if [ ! -e "$ETC_DIR/$name" ]; then
				cp -p "$f" "$ETC_DIR/$name"
			fi
		done
	fi

	if [ -d "$ex/systemd" ] && [ -d "$UNIT_DIR" ]; then
		for f in "$ex/systemd"/*; do
			[ -e "$f" ] || continue
			name="$(basename "$f")"
			if [ ! -e "$UNIT_DIR/$name" ]; then
				cp -p "$f" "$UNIT_DIR/$name"
				UNIT_ADDED=1
			fi
		done
	fi

	printf '%s\n' "$remote_sha" > "$STATE_DIR/$pkg"
	UPDATED="${UPDATED:+$UPDATED }$pkg"
}

for p in $PKGS; do
	install_pkg "$p"
done

if [ "$UNIT_ADDED" -eq 1 ] && command -v systemctl >/dev/null 2>&1; then
	systemctl daemon-reload
fi

if [ -n "$UPDATED" ]; then
	echo "==> Updated: $UPDATED"
	echo "    (Restart running services manually if needed: systemctl restart <service>)"
else
	echo "==> All packages are up to date."
fi
