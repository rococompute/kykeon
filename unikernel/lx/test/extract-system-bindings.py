#!/usr/bin/env python3
"""Exercise the checked dispatch case and actual production system providers."""
import markerless_projection
from pathlib import Path
import sys
from syscall_projection import route_fields
from syscall_effects_projection import boxed_source

source, signature, providers = (markerless_projection.read_source(Path(path)) for path in sys.argv[1:4])
helper_source=boxed_source(source,"system")
helper = helper_source[helper_source.index("let system_effects "):helper_source.index("let syscall_path_log ")]
assert "Kernel_guest_services.system" in helper
fields = route_fields(signature, providers, "system_plan", {
    "system_run": "Kernel_syscall_providers.apply_thread Kernel_system.run system_effects",
    "process": "(fun _ -> ())",
    "read_register": "(fun _ index -> a index)",
})
prefix = '''module O = Ocaml_kernel_system_reference
module Guest = O.Guest
module Mem = O.Mem
module Mirage_crypto_rng = O.Mirage_crypto_rng
let mono_ns = O.mono_ns
let real_s = O.real_s
let ts_ns = O.ts_ns
let write_ts = O.write_ts
let uname_buf = O.uname_buf
let wait_until ?deadline (th : unit) condition = O.wait_until ~deadline:(Option.get deadline) th condition
'''
Path(sys.argv[4]).write_text(prefix + helper + '''
let syscall th a kind =
  let routes = Kernel_syscall_dispatch.{
''' + fields + '''
  } in
  Kernel_syscall_dispatch.dispatch_with routes (fun _ _ _ -> kind) 0 0 th 0
''')
