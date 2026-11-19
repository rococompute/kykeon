# Build the agent unikernel without touching the shared opam switch:
# the duniverse is vendored (copied from solo5-mac's test matrix), so
# `make depends` is never needed.
#
# The unikernel is linked at TEXT_START (3 GiB) instead of solo5's 1 MiB so
# that the guest's non-PIE Linux executables (linked at 0x400000 or
# 0x1000000) fit below it.  Run with --mem=4096.

TEXT_START ?= 0xC0000000
SOLO5_LIB := $(shell opam var prefix --switch hvf)/lib/aarch64-solo5-none-static

all: dist/agent.hvt

# A custom solo5 "ABI" for the ld wrapper: -z solo5-abi=hvthigh makes it
# use ldscripts/solo5_hvthigh.lds (TEXT_START moved) and the hvt bindings.
ldscripts/solo5_hvthigh.lds: $(SOLO5_LIB)/solo5_hvt.lds
	mkdir -p ldscripts
	sed 's/^TEXT_START = 0x100000;/TEXT_START = $(TEXT_START);/' $< > $@
	grep -q 'TEXT_START = $(TEXT_START);' $@
	ln -sf $(SOLO5_LIB)/solo5_hvt.o ldscripts/solo5_hvthigh.o

dune.build: config.ml
	mirage configure -t hvt
	# link with our high linker script instead of -z solo5-abi=hvt
	sed -i '' 's|-cclib "-z solo5-abi=hvt"|-cclib "-z solo5-abi=hvthigh" -cclib "-L$(CURDIR)/ldscripts"|' dune.build
	grep -q hvthigh dune.build

dist/agent.hvt: ldscripts/solo5_hvthigh.lds dune.build $(wildcard *.ml lx/*.ml lx/*.c)
	dune build --root . --profile release ./dist/agent.hvt 2>&1 | grep -v '^\s*$$' | head -80
	test -f dist/agent.hvt

clean:
	rm -rf _build dist dune.build mirage ldscripts

.PHONY: all clean
