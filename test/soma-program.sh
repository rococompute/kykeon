#!/bin/sh
# Exercise the dummy shell's ELF child launch, input and output drains.
printf 'program-input\n' | /opt/prime/python/bin/python3.11 /usr/bin/soma-kernel.py --program-check
status=$?
[ "$status" -eq 7 ] || exit 1
printf 'soma-program: ok\n'
