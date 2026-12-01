# IRL HUD

A home-screen web app that puts game-style HUD pieces (interaction prompts, status bars, markers, mission text, wanted stars, failed/wasted screens) on your own photos.

- Works offline once it has been opened once.
- Everything happens on the device: photos never leave the phone.
- **Save to Photos** opens the iPhone share sheet. Choose **Save Image**.

## Files

| File | What it does |
| --- | --- |
| `index.html` | The whole app (fonts and icons are built in) |
| `manifest.webmanifest` | App name, colours and icons for installing |
| `sw.js` | Service worker that makes it work offline |
| `icons/` | Home-screen and favicon icons |

## Host it

It must be served over HTTPS for installing and offline mode to work. Any static host works.

**Cloudflare Pages** (from this folder):

```sh
npx wrangler pages deploy . --project-name irl-hud
```

You can also upload the folder in the Cloudflare dashboard: Workers & Pages → Create → Pages → Upload assets.

**GitHub Pages**: push this folder to a repo, then go to Settings → Pages → Deploy from a branch → `main` / root.

**Your own server (Ubuntu/Debian VPS)**: this repo is private, so the server needs a GitHub token that can read it (a fine-grained token with read-only *Contents* access to `nankhor/irl-hud` is enough). Run this on the server; it asks for the token without saving it in your shell history, downloads the latest version and deploys it:

```sh
read -rsp "GitHub token: " T; echo; cd ~ && rm -rf irl-hud-main && mkdir irl-hud-main && curl -fsSL -H "Authorization: Bearer $T" https://api.github.com/repos/nankhor/irl-hud/tarball/main | tar xz -C irl-hud-main --strip-components=1 && sudo bash irl-hud-main/deploy.sh; unset T
```

Run the same command again to update. You can also upload `irl-hud-app.zip` yourself and run `cd ~ && python3 -m zipfile -e irl-hud-app.zip . && sudo bash irl-hud/deploy.sh`.

With no argument it serves the app at `https://irlhud.<server-ip-with-dashes>.sslip.io`, which points at your server without any DNS setup. Pass your own domain instead if you have one: `sudo bash irl-hud/deploy.sh hud.example.com`.

The script copies the app to `/var/www/irl-hud`, then:
- installs Caddy if nothing serves ports 80/443 yet,
- or adds a new site to the Caddy or nginx you already run (backing up the config and checking it before reloading),
- or stops and tells you, if something else holds those ports.

Existing sites are never edited. Ports 80 and 443 must be open in the Hostinger firewall.

## Install on iPhone

1. Open the site in Safari.
2. Tap **Share** → **Add to Home Screen**.
3. Open it from the home screen. It runs full screen and works offline.

## Ship an update

Edit the files, then change `V = 'irlhud-v1'` in `sw.js` to a new value (for example `irlhud-v2`) so phones fetch the new version.
