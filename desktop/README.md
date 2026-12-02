# Neutro — desktop shell

A Tauri webview (built with [Pake](https://github.com/tw93/pake)) pointed at a
running Neutro host. There is no separate desktop UI: it renders the same
server-rendered pages the browser gets, so a new web screen ships to the
desktop app without touching this directory.

## Build

```bash
./desktop/build.sh                             # against http://lvh.me:3000
NEUTRO_URL=https://app.neutro.io ./desktop/build.sh
```

Output lands in `desktop/out/`. First build compiles Rust and takes a few
minutes; later builds are fast.

Requires node, Rust, and the Xcode command line tools.

## Decisions baked into the build

| Choice | Why |
| --- | --- |
| Opens the **apex host**, not an org subdomain | One stable host holds the session, then redirects into whichever org you pick. A wrapper pinned to one org would need a rebuild per tenant. |
| `--internal-url-regex` covers `*.lvh.me` | Tenancy lives on subdomains, so moving from the login host into an org has to stay inside the window instead of bouncing to the system browser. Override with `NEUTRO_INTERNAL_REGEX` when the production domain lands. |
| Native title bar kept | The web header is not draggable, so hiding the title bar would leave the window hard to move. |
| 1280×840 default | The Ask screen is a two-pane split; narrower than ~1100 collapses it to one column. |

## What this is not

- **Not a file manager.** It cannot watch a local folder and sync it. Ingestion
  is upload or drag-drop of `.md` and `.zip` inside the app. A real local-folder
  agent needs a Tauri sidecar or a separate daemon, which is a later phase.
- **Not distributable yet.** With no deployed host, a build points at a dev
  server on this machine. It becomes shippable when there is a production URL.
- **Not signed.** No Developer ID signing or notarization, so macOS will warn on
  first open (right click, Open). Signing is a release concern, not a build one.

## Icon

`icon.icns` is generated from `icon-1024.png` (the wordmark's `n` plus the teal
accent dot). To change it, edit the PNG and rerun:

```bash
cd desktop && rm -rf icon.iconset && mkdir icon.iconset
for s in 16 32 64 128 256 512; do
  magick icon-1024.png -resize ${s}x${s} icon.iconset/icon_${s}x${s}.png
  magick icon-1024.png -resize $((s*2))x$((s*2)) icon.iconset/icon_${s}x${s}@2x.png
done
iconutil -c icns icon.iconset -o icon.icns
```
