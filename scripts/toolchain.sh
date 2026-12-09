# Sourced by kykeon's scripts: enter kykeon's opam switch, which holds
# solo5 (solo5-hvt, solo5-vmnet, the cross toolchain), ocaml-solo5 and
# mirage from the rococompute/mirage-mac overlay. scripts/setup-toolchain.sh
# creates it. KYKEON_SWITCH names another switch with the same packages.
: "${KYKEON_SWITCH:=kykeon}"
if ! kykeon_switch_env=$(opam env --switch "$KYKEON_SWITCH" --set-switch); then
  echo "kykeon: could not enter opam switch '$KYKEON_SWITCH'." >&2
  echo "  Create it: $(cd "$(dirname "$0")" && pwd)/setup-toolchain.sh" >&2
  echo "  Or use another one: KYKEON_SWITCH=<switch with solo5, ocaml-solo5, mirage>" >&2
  exit 2
fi
eval "$kykeon_switch_env"
unset kykeon_switch_env
# The unikernel declares solo5 user memory (unikernel/config.ml); an older
# solo5-hvt refuses to run it ("declared but not attached").
if ! grep -q SOLO5_HAVE_USER_MEMORY "$OPAM_SWITCH_PREFIX/include/solo5/solo5.h" 2>/dev/null; then
  echo "kykeon: solo5 in switch '$KYKEON_SWITCH' has no user memory (needs solo5 0.13.0+hvf.4 or later)." >&2
  echo "  Use kykeon's own switch instead: unset KYKEON_SWITCH and run $(cd "$(dirname "$0")" && pwd)/setup-toolchain.sh" >&2
  exit 2
fi
