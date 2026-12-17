# Outlines

A macOS menu bar app that turns the **edges and corners of your trackpad** into
controls, using one-finger gestures that start at the border.

| Gesture | Action |
|---|---|
| Slide up/down along the **right** edge | Volume |
| Slide up/down along the **left** edge | Screen brightness |
| Slide along the **top** edge | Keyboard backlight |
| Swipe left/right along the **bottom** edge | Previous / next track |
| Double click (or double tap) in any of the **4 corners** | Configurable action |

Corner actions: presets, a Shortcuts app shortcut, open an app, a key
combination, or a shell command.

## Requirements
- macOS 14 or later (Apple Silicon; tested on macOS 26.6)
- Xcode Command Line Tools (`xcode-select --install`). Full Xcode is **not** needed.

## Build and run
```sh
make check   # build and run the self-check suite (15 cases)
make run     # build, sign, install to /Applications and open
```
Other targets: `make app` (builds `build/Outlines.app`), `make install`, `make clean`.
Do not run the raw binary from `.build/`; use `make run`.

## Permissions
Outlines asks for **Accessibility** access. It is used only to hold the cursor
in place during an edge gesture and to detect the physical double click in the
corners. Grant it in System Settings > Privacy & Security > Accessibility.

## Configuring corners
Click the menu bar icon, open a corner (e.g. "Top left") and pick an action:
preset, Shortcuts shortcut, app, keys or command. The UI is currently in
Brazilian Portuguese. Settings are stored in UserDefaults
(`local.luis.outlines`, key `settings.v1`).

On Macs with a notch and a crowded menu bar the icon can hide behind the
notch. Opening the app again (Spotlight, or `open /Applications/Outlines.app`)
shows the menu at the cursor.

## Stable signing identity
`make` signs with the identity named by `SIGN_ID` (default
`Bordas Local Signing`). If it is not in your keychain, the app is signed
ad-hoc and you must **grant Accessibility again after every build**. To avoid
that, create a local self-signed code-signing identity once:

```sh
cat > cs.cnf <<'CNF'
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = My Local Signing
[ext]
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CNF
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -keyout cs.key -out cs.crt -config cs.cnf
openssl pkcs12 -export -legacy -inkey cs.key -in cs.crt -out cs.p12 -passout pass:temp
security import cs.p12 -k ~/Library/Keychains/login.keychain-db \
  -P temp -T /usr/bin/codesign
rm cs.cnf cs.key cs.crt cs.p12
make SIGN_ID="My Local Signing" run
```
You may need to mark the certificate as trusted for code signing in Keychain Access.

## Architecture
- `Sources/OutlinesCore` - pure, tested gesture logic (no AppKit).
- `Sources/Outlines` - the menu bar app: multitouch capture, system controls,
  event tap, settings, menu, HUD.
- `Sources/OutlinesCheck` - self-check executable run by `make check`
  (replaces XCTest, which needs Xcode).

## Warning: private APIs
Outlines uses **private Apple frameworks** (MultitouchSupport, DisplayServices,
CoreBrightness), loaded at runtime with `dlopen`. They are undocumented and
**may break with any macOS update**. For the same reason the app cannot be
distributed on the Mac App Store. Use at your own risk.

## Contributing
See [CONTRIBUTING.md](CONTRIBUTING.md). Bug reports: please include your macOS
version, Mac model, trackpad type and the relevant lines of
`~/Library/Logs/Outlines.log`.

## License
MIT - see [LICENSE](LICENSE).

## Em português
Outlines é um app de barra de menus para macOS que transforma as bordas e os
cantos do trackpad em controles com gestos de um dedo: borda direita = volume,
esquerda = brilho, topo = luz do teclado, base = próxima/anterior música e
duplo clique nos 4 cantos = ação configurável. Requer macOS 14+ e as Command
Line Tools (sem Xcode). Use `make check` para validar e `make run` para
instalar. Atenção: usa frameworks privados da Apple, que podem quebrar em
atualizações do macOS. A interface está em português do Brasil.
