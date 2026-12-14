# Packaging for extensions.gnome.org.
#
# `gnome-extensions pack` only bundles extension.js, prefs.js, metadata.json and
# stylesheets. Every other module has to be passed with --extra-source, and it
# says nothing when you forget one — the bundle just installs and then fails to
# import. The flags are derived from the sources below so a new module cannot be
# left out, and `verify` fails if anything under extension/ is still missing.

UUID      := merge-workspaces@gokult
BUILD     := build
PACK      := $(BUILD)/$(UUID).shell-extension.zip
IMPLIED   := extension/extension.js extension/prefs.js
EXTRA     := $(filter-out $(IMPLIED),$(wildcard extension/*.js))
EXTRA_ARG := $(addprefix --extra-source=,$(notdir $(EXTRA)))
INPUTS    := $(wildcard extension/*.js) extension/metadata.json \
             $(wildcard extension/schemas/*.gschema.xml)

.PHONY: all pack verify install test clean

all: pack

pack: $(PACK)

$(PACK): $(INPUTS)
	@command -v gnome-extensions >/dev/null 2>&1 || \
	  { echo "gnome-extensions not found (it ships with gnome-shell)"; exit 1; }
	@mkdir -p $(BUILD)
	gnome-extensions pack extension --out-dir $(BUILD) $(EXTRA_ARG) --force
	@$(MAKE) --no-print-directory verify

verify: $(PACK)
	@missing=0; \
	for f in extension/*.js extension/schemas/*.xml; do \
	  name=$${f#extension/}; \
	  if ! unzip -l $(PACK) "$$name" >/dev/null 2>&1; then \
	    echo "missing from $(PACK): $$name"; missing=1; \
	  fi; \
	done; \
	if [ $$missing -eq 0 ]; then echo "$(PACK): every source is bundled"; fi; \
	[ $$missing -eq 0 ]

install:
	./install.sh

test:
	node test/workspaces.test.mjs
	./test/prefs.sh
	./test/smoke.sh

clean:
	rm -rf $(BUILD)
