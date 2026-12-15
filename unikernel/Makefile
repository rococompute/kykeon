# Build checked Soma products before configuring or linking the unikernel.
# The native graph owns extraction, proof policies, whole-file publication and
# the closed list of modules Dune may compile. No Python runs in this build path.
KYKEON_SWITCH ?= kykeon
SOMA ?= $(abspath ../../soma/_build/install/default/bin/soma)
OPAM_EXEC ?= opam exec --switch=$(KYKEON_SWITCH) --
SOMA_BUILD_CONFIG ?= ../kykeon.build.toml
SOMA_IMAGE_CONFIG ?= ../kykeon-image.build.toml

# A checkout-local Solo5 selection pairs the tender with its optional guest ABI.
local_hvt_header := $(abspath ../build/local-solo5/include/hvt_abi.h)
ifneq ($(wildcard $(local_hvt_header)),)
export KYKEON_HVT_ABI_HEADER ?= $(local_hvt_header)
endif

all: dist/agent.hvt

# Always recheck Source policies; unchanged products retain their bytes/mtimes.
soma-products:
	$(OPAM_EXEC) "$(SOMA)" project build --config "$(SOMA_BUILD_CONFIG)"
	$(OPAM_EXEC) "$(SOMA)" project build --config "$(SOMA_IMAGE_CONFIG)"

# Preserve the familiar public entry points through the one checked graph.
soma-allocator soma-shell soma-kernel soma-shell-catalog: soma-products

config.ml: soma.toml | soma-products
	@set -e; tmp=$$(mktemp "$@.XXXXXXXX"); trap 'rm -f "$$tmp"' EXIT HUP INT TERM; \
	  $(OPAM_EXEC) "$(SOMA)" mirage-config . > "$$tmp"; mv "$$tmp" "$@"

mirage/main.ml: config.ml dune-project dune.build | soma-products
	$(OPAM_EXEC) mirage configure -t hvt

# Apply the guest DHCP lifecycle fix to the fetched Mirage dependency.
# A changed upstream source must either contain the patch or accept it cleanly.
dhcp-client: mirage/main.ml
	@cd duniverse/charrua && { patch -p1 -Rf --dry-run < ../../patches/charrua-lease.patch >/dev/null 2>&1 || \
	  { patch -p1 -f --dry-run < ../../patches/charrua-lease.patch && patch -p1 -f < ../../patches/charrua-lease.patch; }; }

dist/agent.hvt: soma-products dhcp-client
	$(OPAM_EXEC) dune build --root . --profile release ./dist/agent.hvt
	test -f dist/agent.hvt

# Generated individual units are also available through the native graph.
lx/%.ml lx/%.mli: | soma-products
	@test -f "$@"

lx/build-info/native_modules.sexp: | soma-products
	@test -f "$@"

test: soma-products mirage/main.ml
	$(OPAM_EXEC) dune build --root . --profile release @lx/test/runtest

# These Python programs are differential/negative test harnesses, not builders.
test-soma: soma-products
	python3 ../soma/test-allocator.py
	python3 ../soma/test-required-invariants.py

audit-soma:
	$(OPAM_EXEC) "$(SOMA)" project audit --config "$(SOMA_BUILD_CONFIG)"
	$(OPAM_EXEC) "$(SOMA)" project audit --config "$(SOMA_IMAGE_CONFIG)"

clean:
	rm -rf _build dist/agent.hvt mirage .extract .receipts .lock build-info lx/.extract lx/.products lx/.receipts lx/.lock lx/native_modules.sexp lx/build-info

.PHONY: dhcp-client all clean test test-soma audit-soma soma-products soma-allocator soma-shell soma-kernel soma-shell-catalog
