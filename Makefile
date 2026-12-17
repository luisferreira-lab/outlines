APP_NAME := Outlines
SIGN_ID ?= Bordas Local Signing
APP := build/$(APP_NAME).app
BIN_DIR = $(shell swift build -c release --show-bin-path)

.DEFAULT_GOAL := check
.PHONY: all default build check app install run clean

all default: check

build:
	swift build -c release --product Outlines

check:
	swift run -c release OutlinesCheck

app: build
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS
	cp $(BIN_DIR)/$(APP_NAME) $(APP)/Contents/MacOS/$(APP_NAME)
	cp Resources/Info.plist $(APP)/Contents/Info.plist
	if [ -f Resources/AppIcon.icns ]; then mkdir -p $(APP)/Contents/Resources && cp Resources/AppIcon.icns $(APP)/Contents/Resources/; fi
	@if security find-identity -p codesigning | grep -q "$(SIGN_ID)"; then \
		codesign --force --sign "$(SIGN_ID)" --identifier local.luis.outlines $(APP); \
	else \
		echo "warning: signing identity '$(SIGN_ID)' not found; signing ad-hoc."; \
		echo "warning: the Accessibility permission must be granted again after every build."; \
		echo "warning: see README (Stable signing identity) or pass SIGN_ID=..."; \
		codesign --force --sign - --identifier local.luis.outlines $(APP); \
	fi

install: app
	@if pgrep -x $(APP_NAME) >/dev/null; then \
		osascript -e 'quit app "$(APP_NAME)"' >/dev/null 2>&1; \
		i=0; while pgrep -x $(APP_NAME) >/dev/null && [ $$i -lt 25 ]; do sleep 0.2; i=$$((i+1)); done; \
		pkill -x $(APP_NAME) 2>/dev/null || true; \
	fi
	rm -rf /Applications/$(APP_NAME).app
	ditto $(APP) /Applications/$(APP_NAME).app

run: install
	open /Applications/$(APP_NAME).app

clean:
	rm -rf .build build
