# Build the agent unikernel. The duniverse is vendored (copied from
# solo5-mac's test matrix), so `make depends` is never needed: the tools come
# from kykeon's opam switch (../scripts/setup-toolchain.sh creates it), or
# from PATH with OPAM_EXEC= .
#
# config.ml links the unikernel at 3 GiB (~text_start) and declares the solo5
# user memory below it (~user_memory), where the guest's non-PIE Linux
# executables (linked at 0x400000 or 0x1000000) are loaded and run. Run with
# --mem=4096. Needs solo5 and mirage with user memory (solo5-mac).

KYKEON_SWITCH ?= kykeon
OPAM_EXEC ?= opam exec --switch=$(KYKEON_SWITCH) --

all: dist/agent.hvt

dune.build: config.ml
	$(OPAM_EXEC) mirage configure -t hvt

dist/agent.hvt: dune.build $(wildcard *.ml lx/*.ml lx/*.c)
	$(OPAM_EXEC) dune build --root . --profile release ./dist/agent.hvt
	test -f dist/agent.hvt

# the dummy shell's cases (lx/test/*.sh), run on the host
test:
	$(OPAM_EXEC) dune build --root . --profile release @lx/test/runtest

clean:
	rm -rf _build dist/agent.hvt dune.build mirage

.PHONY: all clean test
