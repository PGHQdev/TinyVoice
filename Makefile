APP := build/TinyVoice.app
ASR := vendor/tinyasr/target/release/libtinyasr.a
# macOS ties permissions to the signature. A certificate keeps them after a rebuild; ad-hoc ("-") does not.
SIGN ?= $(or $(shell security find-identity -v -p codesigning | awk '/Apple Development/ {print $$2; exit}'),-)

app: $(APP)

vendor/models/tinypar.tpar: fetch.sh
	./fetch.sh
	@touch $@

$(ASR): vendor/models/tinypar.tpar
	MACOSX_DEPLOYMENT_TARGET=13.0 cargo build --release --features c-api --manifest-path vendor/tinyasr/Cargo.toml
	@touch $@

$(APP): $(ASR) Info.plist LICENSE LICENSE-silero-vad $(wildcard Sources/* Resources/*)
	rm -rf $@
	mkdir -p $@/Contents/MacOS $@/Contents/Resources
	swiftc -O -swift-version 5 -target arm64-apple-macos13.0 -import-objc-header Sources/bridge.h \
		-Xcc -Ivendor/tinyasr/include Sources/*.swift $(ASR) -Xlinker -dead_strip -o $@/Contents/MacOS/TinyVoice
	strip -x $@/Contents/MacOS/TinyVoice
	cp Info.plist $@/Contents/
	cp vendor/models/* Resources/* $@/Contents/Resources/
	cp LICENSE LICENSE-silero-vad $@/Contents/Resources/
	cp vendor/tinyasr/LICENSE $@/Contents/Resources/LICENSE-tinyasr
	codesign --force --sign "$(SIGN)" $@

test:
	@mkdir -p build
	swiftc -swift-version 5 Tests/main.swift Sources/TextCleaner.swift Sources/Language.swift Sources/Dictionary.swift Sources/History.swift Sources/HoldDetector.swift Sources/Updater.swift -o build/tests
	./build/tests

install: app
	-pkill -x TinyVoice
	rm -rf /Applications/TinyVoice.app
	cp -R $(APP) /Applications/
	open /Applications/TinyVoice.app

# The files that install.sh and the updater download from a GitHub release.
# The self-signed "TinyVoice" certificate keeps the developer's name out of the public app. Every release needs the
# same one: with another certificate, installed copies refuse the update and macOS forgets their permissions.
# Signing over a signature leaves the old name in the file, so remove that signature first.
RELEASE_SIGN := E7EA5348733154E8991C40EDF1F12F5422001E32
dist: app
	rm -rf build/dist
	mkdir build/dist
	cp -R $(APP) build/dist/
	codesign --remove-signature build/dist/TinyVoice.app
	codesign --force --sign "$(RELEASE_SIGN)" build/dist/TinyVoice.app
	codesign -d -r- build/dist/TinyVoice.app 2>/dev/null | grep -qi 'certificate leaf = H"$(RELEASE_SIGN)"'
	! grep -rqa 'Apple Development\|Developer ID' build/dist
	ditto -c -k --norsrc --keepParent build/dist/TinyVoice.app build/dist/TinyVoice.zip
	cd build/dist && shasum -a 256 TinyVoice.zip > TinyVoice.zip.sha256
	plutil -extract CFBundleShortVersionString raw -o build/dist/version.txt Info.plist

.PHONY: app test install dist
