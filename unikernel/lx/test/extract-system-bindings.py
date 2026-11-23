#!/usr/bin/env python3
"""Typecheck and exercise the actual production system-call bridges on host."""
from pathlib import Path
import sys
source=Path(sys.argv[1]).read_text()
helper=source[source.index('let system_effects '):source.index('let syscall th nr')]
a=source.index('  (* --- time --- *)')
b=source.index('  | Dispatch.Sys_futex',a)
c=source.index('  (* --- system info --- *)',b)
d=source.index('  (* --- sockets:',c)
prefix='''module O=Ocaml_kernel_system_reference
module Guest=O.Guest
module Mem=O.Mem
module Mirage_crypto_rng=O.Mirage_crypto_rng
module Dispatch=Kernel_syscall
let mono_ns=O.mono_ns
let real_s=O.real_s
let ts_ns=O.ts_ns
let write_ts=O.write_ts
let uname_buf=O.uname_buf
let wait_until=O.wait_until
'''
Path(sys.argv[2]).write_text(prefix+helper+'let syscall th a kind=match kind with\n'+source[a:b]+source[c:d]+'|_->invalid_arg"unsupported bridge"\n')
