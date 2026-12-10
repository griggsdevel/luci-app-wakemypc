#!/bin/sh
#
# WakeMyPc updater for OpenWrt
#
# Usage:
#   wget -qO- https://raw.githubusercontent.com/griggsdevel/luci-app-wakemypc/main/update.sh | sh
#
# Non-interactive (used by the LuCI "Update" button):
#   NONINTERACTIVE=1 sh /usr/lib/wakemypc/update.sh
#
# Copyright (c) 2026 WakeMyPc contributors
# License: MIT
#

REPO="griggsdevel/luci-app-wakemypc"
BRANCH="${WAKEMYPC_BRANCH:-main}"
RAW="https://raw.githubusercontent.com/${REPO}/${BRANCH}"

BOT_BIN="/usr/bin/wakemypc"
VERSION_FILE="/usr/lib/wakemypc/VERSION"
OFFSET_ETC="/etc/wakemypc.offset"
OFFSET_TMP="/tmp/wakemypc.offset"
BOOTSTRAP_FILE="/etc/wakemypc.bootstrap"
TMP="/tmp/wakemypc.update.$$"

say() { printf '%s\n' "$*"; }
die() { say "❌ $*"; rm -rf "$TMP"; exit 1; }

ask() {
	printf '%s' "$1"
	ans=""
	if [ -r /dev/tty ]; then
		read -r ans < /dev/tty 2>/dev/null
	fi
	ans=$(printf '%s' "$ans" | tr -d ' \t\r\n' | tr 'A-Z' 'a-z')
}

# raw.githubusercontent.com is cached for up to 5 minutes; a unique query
# string makes sure the freshly pushed release is visible immediately.
fetch() {
	_url="$1"
	_out="$2"
	_sep='?'
	case "$_url" in
		*\?*) _sep='&' ;;
	esac
	_url="${_url}${_sep}_wmp=$(date +%s)"

	if command -v curl >/dev/null 2>&1; then
		curl -fsSL --max-time 60 -H "Cache-Control: no-cache" "$_url" -o "$_out"
	elif command -v wget >/dev/null 2>&1; then
		wget -q -O "$_out" "$_url"
	else
		return 1
	fi
}

ver_of() {
	sed -n 's/^BOT_VERSION="\(.*\)"$/\1/p' "$1" 2>/dev/null | head -n 1
}

pkg_ver_of() {
	sed -n 's/^PKG_VERSION:=\(.*\)$/\1/p' "$1" 2>/dev/null | head -n 1
}

ver_trim() {
	tr -d ' \t\r\n' < "$1" 2>/dev/null
}

# ver_gt A B -> exit 0 when A > B
ver_gt() {
	awk -v a="$1" -v b="$2" 'BEGIN {
		n = split(a, x, ".");
		m = split(b, y, ".");
		if (m > n) n = m;
		for (i = 1; i <= n; i++) {
			ai = (i in x) ? x[i] + 0 : 0;
			bi = (i in y) ? y[i] + 0 : 0;
			if (ai > bi) exit 0;
			if (ai < bi) exit 1;
		}
		exit 1;
	}'
}

# Fill options added in 1.0.13 and resolve proxy/google_url. Safe to run on
# every update, including the "already latest" path.
migrate_config() {
	CFG_CHANGED=0

	if [ -z "$(uci -q get wakemypc.bot.proxy)" ]; then
		uci -q set wakemypc.bot.proxy='cloudflare'
		CFG_CHANGED=1
	fi
	if ! uci -q get wakemypc.bot.google_url >/dev/null 2>&1; then
		uci -q set wakemypc.bot.google_url=''
		CFG_CHANGED=1
	fi
	if ! uci -q get wakemypc.bot.route_fix >/dev/null 2>&1; then
		uci -q set wakemypc.bot.route_fix='1'
		CFG_CHANGED=1
	fi

	PROXY=$(uci -q get wakemypc.bot.proxy)
	GOOGLE=$(uci -q get wakemypc.bot.google_url)
	API_BASE=$(uci -q get wakemypc.bot.api_base)

	case "$API_BASE" in
		*script.google.com*)
			if [ -z "$PROXY" ] || [ "$PROXY" = "cloudflare" ]; then
				uci -q set wakemypc.bot.proxy='google'
				PROXY='google'
				CFG_CHANGED=1
			fi
			if [ -z "$GOOGLE" ]; then
				uci -q set wakemypc.bot.google_url="$API_BASE"
				GOOGLE="$API_BASE"
				CFG_CHANGED=1
			fi
			;;
	esac

	if [ "$PROXY" = "google" ] && [ -n "$GOOGLE" ] && [ "$API_BASE" != "$GOOGLE" ]; then
		uci -q set wakemypc.bot.api_base="$GOOGLE"
		CFG_CHANGED=1
	fi

	[ "$CFG_CHANGED" = "1" ] && uci commit wakemypc
}

# 1.0.12 kept the offset in /tmp; move it to /etc and mark a bootstrap so the
# old unanswered commands are not re-answered.
migrate_offset() {
	if [ ! -f "$OFFSET_ETC" ] && [ -f "$OFFSET_TMP" ]; then
		cp "$OFFSET_TMP" "$OFFSET_ETC" 2>/dev/null && touch "$BOOTSTRAP_FILE"
	fi
}

# raw.githubusercontent.com keeps a 5-minute CDN cache and ignores cache-busting
# query strings. When updating from "main", resolve the current commit SHA via
# the GitHub API and download immutable files by that SHA instead.
resolve_raw_sha() {
	[ "$BRANCH" = "main" ] || return 0

	_api="https://api.github.com/repos/${REPO}/git/ref/heads/main"
	_json=""

	if command -v curl >/dev/null 2>&1; then
		_json=$(curl -fsSL --max-time 8 \
			-H 'Accept: application/vnd.github+json' \
			-H 'User-Agent: luci-app-wakemypc' "$_api" 2>/dev/null)
	elif command -v wget >/dev/null 2>&1; then
		_json=$(wget -qO- --timeout=8 "$_api" 2>/dev/null)
	fi

	_sha=$(printf '%s' "$_json" | sed -n 's/.*"sha"[ ]*:[ ]*"\([0-9a-f][0-9a-f]*\)".*/\1/p' | head -n 1)

	if [ -n "$_sha" ]; then
		RAW="https://raw.githubusercontent.com/${REPO}/${_sha}"
		say "→ GitHub main = $_sha"
	fi
}

say ""
say "══════════════════════════════════════════"
say "  WakeMyPc updater"
say "══════════════════════════════════════════"
say ""

[ -f /etc/openwrt_release ] || die "Это не OpenWrt."
[ "$(id -u)" = "0" ] || die "Нужны права root."
[ -f "$BOT_BIN" ] || die "WakeMyPc не установлен ($BOT_BIN отсутствует). Сначала запусти install.sh."

resolve_raw_sha

# --- 1. Download to temp ---------------------------------------------------

mkdir -p "$TMP" || die "Не могу создать $TMP"

say "→ Скачиваю свежие файлы во временную папку..."
fetch "$RAW/files/usr/bin/wakemypc" "$TMP/wakemypc" || die "Не удалось скачать wakemypc."
fetch "$RAW/files/etc/init.d/wakemypc" "$TMP/init.wakemypc" || die "Не удалось скачать init-скрипт."
fetch "$RAW/files/usr/lib/lua/luci/controller/wakemypc.lua" "$TMP/controller.lua" || die "Не удалось скачать controller."
fetch "$RAW/files/usr/lib/lua/luci/model/cbi/wakemypc.lua" "$TMP/cbi.lua" || die "Не удалось скачать CBI-модель."
fetch "$RAW/files/usr/lib/lua/luci/view/wakemypc/status.htm" "$TMP/status.htm" || die "Не удалось скачать status.htm."
fetch "$RAW/files/usr/lib/lua/luci/view/wakemypc/theme.htm" "$TMP/theme.htm" || say "⚠️  theme.htm не скачался — оформление останется прежним."
fetch "$RAW/files/usr/lib/wakemypc/google-apps-script.gs" "$TMP/google-apps-script.gs" || say "⚠️  google-apps-script.gs не скачался — код прокси в LuCI будет недоступен."
fetch "$RAW/VERSION" "$TMP/VERSION" || say "⚠️  VERSION не скачался — сравниваю только BOT_VERSION."
fetch "$RAW/Makefile" "$TMP/Makefile" || say "⚠️  Makefile не скачался — сравниваю только BOT_VERSION."

# Config/offset migration must also run when the version is already current
# (for example after an upgrade made by the old 1.0.12 updater).
migrate_config
migrate_offset

# --- 2. Compare versions ---------------------------------------------------

NEW_VER=$(ver_of "$TMP/wakemypc")
CUR_VER=$(ver_of "$BOT_BIN")

[ -n "$NEW_VER" ] || die "Не удалось определить версию новых файлов."
[ -n "$CUR_VER" ] || CUR_VER="0.0.0"

NEW_VERSION=""
[ -f "$TMP/VERSION" ] && NEW_VERSION=$(ver_trim "$TMP/VERSION")
NEW_PKG=""
[ -f "$TMP/Makefile" ] && NEW_PKG=$(pkg_ver_of "$TMP/Makefile")

CUR_VERSION=""
[ -f "$VERSION_FILE" ] && CUR_VERSION=$(ver_trim "$VERSION_FILE")
[ -n "$CUR_VERSION" ] || CUR_VERSION="$CUR_VER"

# The newest version in the release: bot script, VERSION file, Makefile.
NEWEST="$NEW_VER"
if [ -n "$NEW_VERSION" ] && ver_gt "$NEW_VERSION" "$NEWEST"; then
	NEWEST="$NEW_VERSION"
fi
if [ -n "$NEW_PKG" ] && ver_gt "$NEW_PKG" "$NEWEST"; then
	NEWEST="$NEW_PKG"
fi

# The installed version is the newest of the bot script and VERSION file.
CUR_MAX="$CUR_VER"
if ver_gt "$CUR_VERSION" "$CUR_MAX"; then
	CUR_MAX="$CUR_VERSION"
fi

say "→ Установлено: $CUR_VER (пакет $CUR_VERSION)   Доступно: $NEW_VER (пакет ${NEW_VERSION:-?})"

if ver_gt "$NEWEST" "$CUR_MAX"; then
	say "→ Есть обновление."
elif ver_gt "$CUR_MAX" "$NEWEST"; then
	say ""
	say "⚠️  Внимание: установленная версия ($CUR_MAX) НОВЕЕ удалённой ($NEWEST)."
	say "    Это откат на более старую версию (например, ветка $BRANCH отстаёт)."
	if [ "${NONINTERACTIVE:-0}" = "1" ]; then
		die "Откат в неинтерактивном режиме не выполняется."
	fi
	ask "    Продолжить? (y/N) "
	case "$ans" in
		y|yes) say "→ Продолжаю (downgrade)." ;;
		*) say "Отменено."; rm -rf "$TMP"; exit 0 ;;
	esac
else
	say "✅ Уже установлена последняя версия ($CUR_MAX). Обновление не требуется."
	if [ ! -f "$VERSION_FILE" ]; then
		printf '%s\n' "$CUR_VER" > "$VERSION_FILE" 2>/dev/null
	fi
	rm -f /tmp/luci-indexcache* 2>/dev/null
	rm -rf /tmp/luci-modulecache 2>/dev/null
	rm -rf "$TMP"
	exit 0
fi

# --- 3. Replace files -------------------------------------------------------

WAS_ENABLED=$(uci -q get wakemypc.bot.enabled)

say "→ Останавливаю бота..."
/etc/init.d/wakemypc stop >/dev/null 2>&1

say "→ Заменяю файлы..."
cp -f "$TMP/wakemypc" "$BOT_BIN" || die "Не удалось заменить $BOT_BIN"
cp -f "$TMP/init.wakemypc" /etc/init.d/wakemypc || die "Не удалось заменить init-скрипт"
cp -f "$TMP/controller.lua" /usr/lib/lua/luci/controller/wakemypc.lua || die "Не удалось заменить controller"
cp -f "$TMP/cbi.lua" /usr/lib/lua/luci/model/cbi/wakemypc.lua || die "Не удалось заменить CBI-модель"
mkdir -p /usr/lib/lua/luci/view/wakemypc
cp -f "$TMP/status.htm" /usr/lib/lua/luci/view/wakemypc/status.htm || die "Не удалось заменить status.htm"
if [ -f "$TMP/theme.htm" ]; then
	cp -f "$TMP/theme.htm" /usr/lib/lua/luci/view/wakemypc/theme.htm || say "⚠️  Не удалось заменить theme.htm"
fi

mkdir -p /usr/lib/wakemypc
if [ -f "$TMP/google-apps-script.gs" ]; then
	cp -f "$TMP/google-apps-script.gs" /usr/lib/wakemypc/google-apps-script.gs \
		|| say "⚠️  Не удалось установить google-apps-script.gs"
fi

INSTALL_VERSION="$NEW_VERSION"
[ -n "$INSTALL_VERSION" ] || INSTALL_VERSION="$NEW_VER"
printf '%s\n' "$INSTALL_VERSION" > "$VERSION_FILE" 2>/dev/null \
	|| say "⚠️  Не удалось записать $VERSION_FILE"

chmod +x "$BOT_BIN" /etc/init.d/wakemypc

# Verify that the files really are the new release.
GOT_VER=$(ver_of "$BOT_BIN")
[ "$GOT_VER" = "$NEW_VER" ] || die "После замены BOT_VERSION=$GOT_VER, ожидалось $NEW_VER"

# uninstall.sh (optional)
fetch "$RAW/uninstall.sh" /usr/lib/wakemypc/uninstall.sh >/dev/null 2>&1
chmod +x /usr/lib/wakemypc/uninstall.sh 2>/dev/null

# Install the freshest updater as well: the next "Update" click must use the
# new logic even when this run was started by the stale 1.0.12 copy.
if fetch "$RAW/update.sh" "$TMP/update.sh"; then
	cp -f "$TMP/update.sh" /usr/lib/wakemypc/update.sh.new 2>/dev/null \
		&& mv -f /usr/lib/wakemypc/update.sh.new /usr/lib/wakemypc/update.sh 2>/dev/null \
		&& chmod +x /usr/lib/wakemypc/update.sh 2>/dev/null
fi

# --- 3b. Migrate config ----------------------------------------------------

# Config and offset were migrated before the version check.

rm -f /tmp/luci-indexcache* 2>/dev/null
rm -rf /tmp/luci-modulecache 2>/dev/null
rm -rf "$TMP"

# --- 4. Restart -------------------------------------------------------------

if [ "$WAS_ENABLED" = "1" ]; then
	say "→ Запускаю бота..."
	/etc/init.d/wakemypc enable >/dev/null 2>&1
	/etc/init.d/wakemypc start >/dev/null 2>&1
fi

say ""
say "✅ Обновлено до $INSTALL_VERSION"
say "   Логи: logread | grep wakemypc"
say ""
