#!/usr/bin/env bash
# Builds the Neutro desktop shell: a Tauri webview (via Pake) pointed at a
# running Neutro host. There is no separate desktop UI — it renders the same
# server-rendered pages, so shipping a web screen ships it to the desktop too.
#
#   ./desktop/build.sh                          # against the local dev server
#   NEUTRO_URL=https://app.neutro.io ./desktop/build.sh
#
# Output lands in desktop/out/.
set -euo pipefail

cd "$(dirname "$0")"

# The wrapper opens the apex login host, not an org subdomain: one stable host
# holds the session, then redirects into whichever org you pick.
URL="${NEUTRO_URL:-http://lvh.me:3000}"

# Tenancy lives on subdomains, so navigation from the login host into an org
# has to stay inside the window instead of bouncing to the system browser.
INTERNAL_REGEX="${NEUTRO_INTERNAL_REGEX:-^https?://([a-z0-9-]+\.)?lvh\.me(:[0-9]+)?/}"
SAFE_DOMAINS="${NEUTRO_SAFE_DOMAINS:-lvh.me}"

mkdir -p out
cd out

# app, not dmg: Tauri's dmg step drives Finder through AppleScript and fails
# outside a GUI session. A dmg only matters for distribution, which is blocked
# on signing and a deployed host anyway. Pass NEUTRO_TARGETS=dmg to try it.
npm exec --yes -- pake-cli "$URL" \
  --name Neutro \
  --title Neutro \
  --identifier com.neutro.desktop \
  --icon ../icon.icns \
  --width 1280 \
  --height 840 \
  --targets "${NEUTRO_TARGETS:-app}" \
  --internal-url-regex "$INTERNAL_REGEX" \
  --safe-domain "$SAFE_DOMAINS" \
  --enable-drag-drop

echo
echo "Built against $URL"
ls -1d ./Neutro.app ./*.dmg 2>/dev/null || true
