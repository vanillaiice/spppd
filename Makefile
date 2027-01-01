.PHONY: art-check sound-check sound-level ai identity run run-log run-phone racelog drift-report swap racelog-events racelog-csv racelog-art replay car-stats lap-data board-maps test test-full test-serial test-visual test-server bench-server test-online test-online-visual listen fx text text-check shading physics sound-report server relay-linux deploy-relay check-relay deploy-backup site-downloads web site site-dev deploy-site itch release-files zip apk aab apk-perf win64 linux macos all clean

# src/config.lua holds the version.
ver := $(shell sed -n 's/.*VERSION = "\(.*\)".*/\1/p' src/config.lua)
name := spppd

# The LÖVE that runs the game here: the LÖVE 12 build bin/love12 is pinned to,
# fetched the first time. make test LOVE=love runs the tests on the system's LÖVE
# instead, e.g. 11.5 to check the browser build (love.js, LÖVE 11.4) still works.
LOVE ?= ./bin/love12
export LOVE

run:
	$(LOVE) .

# The phone game on the desktop, at the A04's size: phone menus, and the touch
# controls worked by the mouse as one finger (auto gas helps). A notch with
# SAFE=left,top,right,bottom, another size with SIZE=852x393.
run-phone:
	SPPPD_PHONE=1 SPPPD_SIZE=$(or $(SIZE),853x384) SPPPD_SAFE=$(SAFE) $(LOVE) .

# The race setup's car stats, measured through the real dynamics. Rerun after
# changing a car or the handling; a test fails until you do.
# How much of each car's character the handling tiers keep. See tests/identity_bench.lua.
identity:
	luajit tests/identity_bench.lua $(ARGS)

car-stats:
	luajit -e 'package.path = "./?.lua;" .. package.path; io.write(require("src.sim.car_stats").file(require("src.entities.garage")))' > src/sim/car_stats_data.lua.tmp
	mv src/sim/car_stats_data.lua.tmp src/sim/car_stats_data.lua

# What the relay's lap boards know of the game: the built-in tracks as this
# version builds them, and the cars. Rerun after changing either; a test fails
# until you do.
lap-data:
	$(LOVE) . --lap-data $(CURDIR)/server/lapdata.json

# The tracks with their sponsor boards numbered, for spppd.xyz/support, and each
# track's boards and start boards as site/src/boards.json. Only changes when the
# boards do, which they mustn't once one is sold.
board-maps:
	mkdir -p site/public/media/boards
	$(LOVE) . --board-maps $(CURDIR)/site/public/media/boards $(CURDIR)/site/src/boards.json

# Simulation, rules, editor and support code. Needs no display. Runs on every core;
# test-serial runs it in one process, in order.
test:
	./bin/test-parallel

# The same, with every car lapping every track every way (test:
# a share of the garage on each). Run it before merging a change to the driving.
test-full:
	SPPPD_TEST_FULL=1 ./bin/test-parallel

test-serial:
	$(LOVE) . --test

# Plays the real game through its real input handlers, on a hidden display of its
# own (Xvfb) and with no sound. VISIBLE=1 shows it on the desktop.
test-visual:
	./bin/hidden-display $(LOVE) . --visual flow

# Compare the working tree with the branch point, or use make listen BASE=<ref>.
BASE ?= $(shell git merge-base master HEAD)
listen:
	@set -eu; \
	ref=$$(git rev-parse --verify "$(BASE)^{commit}"); \
	old=$$(mktemp -d); trap 'rm -f "$$old/audio.lua" "$$old/monster.lua"; rmdir "$$old"' EXIT; \
	git show "$$ref:src/audio.lua" > "$$old/audio.lua"; \
	if git cat-file -e "$$ref:src/entities/vehicles/4wd_monster.lua" 2>/dev/null; then \
	  git show "$$ref:src/entities/vehicles/4wd_monster.lua" > "$$old/monster.lua"; \
	fi; \
	SPPPD_LISTEN_DIR="$$old" SPPPD_LISTEN_REF=$$(git rev-parse --short "$$ref") $(LOVE) . --visual listen

# Race logs (src/race_log.lua): play with every race logged, list them, read
# the drifts in one, export it for training, draw its lap, or watch it again.
# `make swap` drives a log's hands on every car (tests/swap.lua).
# LOG=<file> picks one; without it, the newest. ART=slide colours by slide.
racelog_dir ?= $(or $(XDG_DATA_HOME),$(HOME)/.local/share)/love/spppd/racelogs
LOG ?=
run-log:
	SPPPD_RACELOG=full $(LOVE) .
racelog:
	$(LOVE) . --racelog list
drift-report:
	$(LOVE) . --racelog report "$(LOG)"
racelog-events:
	FILTER="$(FILTER)" $(LOVE) . --racelog events "$(LOG)"
racelog-csv:
	$(LOVE) . --racelog csv "$(LOG)" "$(OUT)"
swap:
	SPPPD_SWAP_MATCH="$(MATCH)" $(LOVE) . --racelog swap "$(LOG)"
racelog-art:
	SPPPD_ART=$(ART) $(LOVE) . --racelog svg "$(LOG)" "$(OUT)"
replay: export SPPPD_REPLAY_LOG = $(LOG)
replay: export SPPPD_REPLAY_REF = $(REF)
replay: export SPPPD_REPLAY_DIR = $(racelog_dir)
replay:
	python3 bin/replay

# The AI's referee and tuner: races AI drivers with no window, on every core.
# make ai ARGS="duel ace pro", "league rookie,pro,ace,new.json", "tune ...",
# "dataset --out ai.csv", "logdata --out people.csv", "levels". See docs/ai-training.md.
ai:
	$(LOVE) . --ai $(ARGS)

# The car effects on the lot, set off and tuned by hand. See tests/fx_bench.lua.
fx:
	$(LOVE) . --visual fx

# What the game says, shown as src/text/*.lua is edited, with what doesn't fit in
# red. SCENE=pause opens a scene of tests/visual.lua. See tests/text_bench.lua.
text:
	SPPPD_SCENE=$(SCENE) $(LOVE) . --visual text

# Every screen at three sizes, listing text that doesn't fit. ARGS=pause for some
# of them, ARGS=--unseen for the lines no screen shows.
text-check:
	LOVE="$(LOVE)" ./bin/text-check $(ARGS)

# How the cars take the light: outline, paint and shadow on sliders. See
# tests/shading_bench.lua.
shading:
	$(LOVE) . --visual shading

# The cars' physics, tuned while the AI drives: car files, the handling tiers and
# the model's constants, on the car as it laps. See tests/physics_bench.lua.
physics:
	$(LOVE) . --visual physics

# What's wrong with the art in assets/, and in the game's save folder. See ART.md.
art-check:
	$(LOVE) . --art-check

# The same for the sounds and songs, and what makes them as loud as the ones they
# replace, in place. Songs need ffmpeg. See SOUND.md.
sound-check:
	$(LOVE) . --sound-check

sound-level:
	$(LOVE) . --sound-level

# Measures every sound and the mix, old against new. See SOUND.md.
# pip install -r tests/sound/requirements.txt first.
sound-report:
	$(LOVE) . --sounds old dist/sfx/old
	$(LOVE) . --sounds new dist/sfx/new
	python3 tests/sound/analyze.py dist/sfx/old --json dist/sfx/old.json > /dev/null
	python3 tests/sound/analyze.py dist/sfx/new --json dist/sfx/new.json
	python3 tests/sound/analyze.py dist/sfx/new --compare dist/sfx/old.json
	python3 tests/sound/mix.py dist/sfx/new --compare dist/sfx/old

test-server:
	cd server && go vet ./... && go test -race ./...

# The relay under load on this machine: how late updates reach the other drivers,
# how many never do, and what it costs in CPU, memory and disk. BASE=master runs
# that ref's relay through the same load, turn about, and shows both. ARGS goes to
# the bench: ARGS="-only stall", ARGS=-list. See server/bench.
bench-server:
	cd server && go build -o ../dist/relay-new . && go build -o ../dist/relay-bench ./bench
ifdef BASE
	rm -rf dist/bench-base && mkdir -p dist/bench-base
	git archive $(BASE) server | tar -x -C dist/bench-base
	cd dist/bench-base/server && go build -o ../../relay-base .
	rm -rf dist/bench-base
	./dist/relay-bench -relay dist/relay-new -base dist/relay-base -rounds 3 $(ARGS)
else
	./dist/relay-bench -relay dist/relay-new $(ARGS)
endif

# Two clients racing through a real relay on this machine.
test-online:
	cd server && go build -o ../dist/relay .
	./dist/relay -addr 127.0.0.1:18080 -db= -temp-db= -quick-fill 2s -status 127.0.0.1:18081 -laps -ranked & pid=$$!; sleep 0.5; \
	SPPPD_RELAY=127.0.0.1:18080 $(LOVE) . --test network; code=$$?; kill $$pid; exit $$code

# The real game online, through its real input handlers, against three bots and a
# real relay. Hidden and silent like test-visual.
test-online-visual:
	cd server && go build -o ../dist/relay .
	./dist/relay -addr 127.0.0.1:18080 -db= -temp-db= -quick-fill 2s & pid=$$!; sleep 0.5; \
	SPPPD_RELAY=127.0.0.1:18080 ./bin/hidden-display $(LOVE) . --visual online; code=$$?; kill $$pid; exit $$code

server:
	mkdir -p dist
	cd server && go build -o ../dist/relay .

# The static binary the server runs. See config/deploy.yml.
# The Go release it's built with, fetched if this machine has an older one: it carries
# the standard library's security fixes. Raise it when govulncheck finds more.
relay-linux:
	mkdir -p dist
	cd server && GOTOOLCHAIN=go1.27.5+auto CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -trimpath -ldflags="-s -w" -o ../dist/relay-linux .

deploy-relay: test-server
	./bin/relay-deploy

# Checks the official relay answers without counting in its analytics. Never point
# the network tests at it: they make rooms and races that end up in the stats.
check-relay:
	./bin/relay-check

# Litestream, which backs the relay's database up to a bucket. See config/litestream.yml.
deploy-backup:
	./bin/backup-deploy

# The website, in site/. It links this version's release builds on GitHub and shows
# their sizes, so build those first with make zip win64 linux macos apk, and make
# ipa once the tag is pushed.
site_files := $(name)-$(ver)-win64.zip $(name)-$(ver)-linux.AppImage $(name)-$(ver)-macos.zip $(name)-$(ver)-android.apk $(name)-$(ver).love $(name)-$(ver)-ios-unsigned.ipa

# Where each release file sits: the IPA in dist/ios/, the rest in dist/.
dist_path = dist/$(if $(filter %.ipa,$1),ios/)$1

release-files:
	@$(foreach f,$(site_files),[ -f $(call dist_path,$f) ] || { echo "$(call dist_path,$f) is missing: run make zip win64 linux macos apk, and make ipa once the tag is pushed"; exit 1; };)

# The unsigned iPhone IPA, built on a GitHub macOS runner from the pushed tag
# v$(ver) by the ipa workflow, and fetched into dist/ios/. It goes on the release with
# the other files.
ipa:
	gh workflow run ipa.yml --ref v$(ver)
	sleep 8
	id=$$(gh run list --workflow ipa.yml --branch v$(ver) -L 1 --json databaseId -q '.[0].databaseId') && \
	  gh run watch $$id --exit-status --interval 30 && \
	  gh run download $$id -n $(name)-$(ver)-ios-unsigned.ipa -D dist/ios

site-downloads: release-files
	rm -rf site/public/download
	{ printf '{"version":"$(ver)","bytes":{' && \
	  sep= && $(foreach f,$(site_files),printf '%s"%s":%s' "$$sep" "$f" "$$(stat -c %s $(call dist_path,$f))" && sep=, &&) \
	  printf '}}\n'; } > site/src/downloads.json

# The browser version, into site/public/play/ for the site's /play/ page.
web:
	cd site && npm ci
	./bin/web-build

site: site-downloads web
	cd site && npm run build

site-dev: site-downloads
	cd site && npm run dev

# Builds the site's image and deploys it behind kamal-proxy. See config/deploy.yml.
deploy-site: site
	./bin/site-deploy

# Uploads this version's release builds to itch.io with butler. Run butler login once
# first. The channel names tell itch which platform each build is for.
itch_game := vanillaiice/spppd

# The browser version goes up too, as the demo played on the page before buying. It
# needs make web first (make deploy-site runs it).
itch: release-files
	./bin/itch-web $(ver) dist/$(name)-$(ver)-web.zip
	butler push dist/$(name)-$(ver)-web.zip $(itch_game):html5 --userversion $(ver)
	butler push dist/$(name)-$(ver)-win64.zip $(itch_game):windows-64 --userversion $(ver)
	butler push dist/$(name)-$(ver)-android.apk $(itch_game):android --userversion $(ver)
	butler push dist/$(name)-$(ver)-linux.AppImage $(itch_game):linux --userversion $(ver)
	butler push dist/$(name)-$(ver)-macos.zip $(itch_game):mac --userversion $(ver)

clean:
	rm -rf dist/

# Tests stay out of the build. bin/bake makes what a first launch would (sounds,
# songs, textures, car sprites) so every build ships it made.
zip:
	mkdir -p dist/
	rm -f dist/${name}-${ver}.love
	./bin/bake dist/baked
	zip -q -9 -r dist/${name}-${ver}.love main.lua conf.lua LICENSE CHANGELOG.md assets src
	cd dist/baked && zip -q -9 -r ../${name}-${ver}.love .

# The phone build. See android/apk.sh for what it needs; F-Droid builds its own
# from source (android/fdroid.yml).
apk: zip
	./android/apk.sh

# The bundle Google Play takes, signed with the upload key: see android/aab.sh.
aab: zip
	./android/aab.sh

# An APK that runs love . --perf as soon as it opens. Read the results with
# adb logcat | grep PERF. It shares the game's save folder but changes nothing in it.
apk-perf:
	rm -rf dist/perf && mkdir -p dist/perf
	cp -r main.lua conf.lua LICENSE CHANGELOG.md assets src tests dist/perf/
	./bin/bake dist/baked && cp -r dist/baked/. dist/perf/
	printf 'local load = love.load\nlove.load = function(args) args[#args + 1] = "--perf" load(args) end\n' >> dist/perf/main.lua
	cd dist/perf && zip -q -9 -r ../spppd-${ver}-perf.love .
	GAME=dist/spppd-${ver}-perf.love OUTPUT=dist/spppd-${ver}-perf.apk ./android/apk.sh

# The desktop builds: LÖVE 12 (bin/love12 fetches it) with the game fused in.
# LÖVE 12 has no 32-bit Windows build.
win64: zip
	src=$$(./bin/love12 --fetch love-windows-x64) && \
	  rm -rf dist/win64 dist/love-win64 && mkdir -p dist/win64 && \
	  unzip -q $$src/love-12.0-win64.zip -d dist/love-win64
	cp dist/love-win64/love-12.0-win64/*.dll dist/love-win64/love-12.0-win64/*.ico dist/win64/
	cp dist/love-win64/love-12.0-win64/license.txt dist/win64/love-license.txt
	./bin/win-icon dist/love-win64/love-12.0-win64/love.exe icons/spppd.ico
	cat dist/love-win64/love-12.0-win64/love.exe dist/${name}-${ver}.love > dist/win64/${name}.exe
	cp LICENSE dist/win64/LICENSE.txt
	cp assets/fonts/OFL.txt assets/fonts/OFL-Barlow.txt dist/win64/
	rm -rf dist/love-win64 dist/${name}-${ver}-win64.zip
	cd dist/win64/ && zip -q -9 -r ../${name}-${ver}-win64.zip .

# One file that runs on most Linux desktops: LÖVE's AppImage with the game inside.
appimagetool := love-binaries/appimagetool-1.9.1-x86_64.AppImage
$(appimagetool):
	mkdir -p love-binaries
	curl -fL -o $@.part https://github.com/AppImage/appimagetool/releases/download/1.9.1/appimagetool-x86_64.AppImage
	chmod +x $@.part && mv $@.part $@

# The part of an AppImage that runs it, pinned too: without one, appimagetool
# fetches the newest from GitHub on every build.
appimage_runtime := love-binaries/appimage-runtime-20251108-x86_64
$(appimage_runtime):
	mkdir -p love-binaries
	curl -fL -o $@.part https://github.com/AppImage/type2-runtime/releases/download/20251108/runtime-x86_64
	mv $@.part $@

linux: zip $(appimagetool) $(appimage_runtime)
	./bin/love12 --version > /dev/null
	rm -rf dist/linux && mkdir -p dist/linux
	cp -a love-binaries/12-*/love-linux-X64.AppImage/squashfs-root dist/linux/SPPPD.AppDir
	cp dist/${name}-${ver}.love dist/linux/SPPPD.AppDir/spppd.love
	sed -i 's|^#FUSE_PATH="$$APPDIR/my_game.love"|FUSE_PATH="$$APPDIR/spppd.love"|' dist/linux/SPPPD.AppDir/AppRun
	grep -q '^FUSE_PATH=' dist/linux/SPPPD.AppDir/AppRun
	rm -f dist/linux/SPPPD.AppDir/love.desktop dist/linux/SPPPD.AppDir/love.svg dist/linux/SPPPD.AppDir/.DirIcon
	cp assets/icon.png dist/linux/SPPPD.AppDir/spppd.png
	printf '[Desktop Entry]\nName=SPPPD\nComment=Top-down arcade racing\nExec=spppd\nType=Application\nCategories=Game;\nTerminal=false\nIcon=spppd\n' > dist/linux/SPPPD.AppDir/spppd.desktop
	cp LICENSE assets/fonts/OFL.txt assets/fonts/OFL-Barlow.txt dist/linux/SPPPD.AppDir/
	rm -f dist/${name}-${ver}-linux.AppImage
	APPIMAGE_EXTRACT_AND_RUN=1 ARCH=x86_64 $(appimagetool) --no-appstream --runtime-file $(appimage_runtime) dist/linux/SPPPD.AppDir dist/${name}-${ver}-linux.AppImage

# An app for macOS 10.15 and later, unsigned: players open it with right-click, Open.
macos: zip
	src=$$(./bin/love12 --fetch love-macos) && \
	  rm -rf dist/macos && mkdir -p dist/macos && \
	  unzip -q $$src/love-macos.zip -d dist/macos
	mv dist/macos/love.app dist/macos/SPPPD.app
	cp dist/${name}-${ver}.love dist/macos/SPPPD.app/Contents/Resources/spppd.love
	cp icons/spppd.icns dist/macos/SPPPD.app/Contents/Resources/spppd.icns
	python3 bin/mac-plist dist/macos/SPPPD.app/Contents/Info.plist ${ver}
	cp LICENSE dist/macos/LICENSE.txt
	rm -f dist/${name}-${ver}-macos.zip
	cd dist/macos && zip -q -9 -y -r ../${name}-${ver}-macos.zip SPPPD.app LICENSE.txt

all: clean zip win64 linux macos

.PHONY: garage
garage:
	@set -eu; \
	ref=$$(git rev-parse --verify "$(BASE)^{commit}"); \
	old=$$(mktemp -d); trap 'rm -f "$$old"/car_*.lua; rmdir "$$old"' EXIT; \
	for file in car_plans car_sprites car_damage car_view; do \
	  git show "$$ref:src/render/$$file.lua" > "$$old/$$file.lua"; \
	done; \
	git show "$$ref:src/render/car_look.lua" > "$$old/car_look.lua" 2>/dev/null || rm -f "$$old/car_look.lua"; \
	SPPPD_GARAGE_DIR="$$old" SPPPD_GARAGE_REF=$$(git rev-parse --short "$$ref") $(LOVE) . --visual garage

.PHONY: garage-sheet
garage-sheet:
	mkdir -p dist/garage
	SPPPD_GARAGE_OUTPUT="$(CURDIR)/dist/garage" $(MAKE) garage

.PHONY: test-garage
test-garage:
	SPPPD_GARAGE_TEST=1 ./bin/hidden-display $(MAKE) garage
