# Sourced by the guest launchers. Mirage names the inverse of KYKEON_IPV6.
case ${KYKEON_IPV6:-0} in
  0) ipv4_only=true ;;
  1) ipv4_only=false ;;
  *) echo 'kykeon: KYKEON_IPV6 must be 0 or 1' >&2; exit 2 ;;
esac
