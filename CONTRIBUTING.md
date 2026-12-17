# Contributing to Outlines

Thanks for helping out! Outlines is a small project; keep changes focused.

## Workflow
1. Fork the repo and create a branch (`git checkout -b my-change`).
2. Make your change in small, well-described commits (explain the why).
3. Run `make check` -- it must pass (15 cases). There is no XCTest because
   only the Command Line Tools are required; new cases go in
   `Sources/OutlinesCheck/main.swift`.
4. Open a pull request describing what changed and how you tested it on a real
   trackpad (macOS version, Mac model).

## Code guidelines
- Gesture logic belongs in `Sources/OutlinesCore` (pure Swift, no AppKit or
  system frameworks) so it stays testable. Add a check case for every change.
- System integration (multitouch, brightness, event tap, UI) lives in
  `Sources/Outlines`.
- Private frameworks are loaded with `dlopen`/`dlsym`; do not add link-time
  dependencies on them.
- Match the surrounding style; no new dependencies without discussion.

## Debugging
- Log: `~/Library/Logs/Outlines.log`.
- Settings: `defaults read local.luis.outlines settings.v1`.
- Do not run the raw binary from `.build/`; use `make run`.

## Ideas
- An app icon (`Resources/AppIcon.icns`, already picked up by the Makefile).
- UI translation to English / proper i18n (the UI is currently Brazilian Portuguese).
- More corner/edge actions.
- Per-device calibration (thresholds in `GestureEngine.swift`).
