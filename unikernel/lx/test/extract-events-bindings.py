#!/usr/bin/env python3
"""Replay the frozen events record with the instrumented native resources."""
import markerless_projection
from pathlib import Path
import sys
source=markerless_projection.read_source(Path(sys.argv[1]))
bridge=markerless_projection.read_source(Path(sys.argv[2]))
assert bridge.startswith("module Events_runtime = Events.NativeBindings")
if '(* BEGIN SOMA GENERATED KERNEL SYSCALL ROUTING *)' in source:
 assembly=source.split('(* BEGIN SOMA GENERATED KERNEL SYSCALL ROUTING *)',1)[1].split('(* END SOMA GENERATED KERNEL SYSCALL ROUTING *)',1)[0]
else:
 assembly = source[source.index("let syscall_routes"):source.index("let syscall =")]
assert "Kernel_syscall_providers" in assembly and "events_effects" in assembly
assert "Kernel_event_providers.events_effects" in source
# Fake native field resources log mutations/queries without replacing policy.
old="timer_get=(fun kind field -> match kind with Timer timer -> (match field with Events.Timer_next -> timer.next | Events.Timer_interval -> timer.interval | Events.Timer_ticks -> timer.ticks) | _ -> assert false);"
new="timer_get=(fun kind field -> match kind with Timer timer -> R.get_timer timer field | _ -> assert false);"
assert bridge.count(old)==1
bridge=bridge.replace(old,new)
old="timer_set=(fun kind field value -> match kind with Timer timer -> (match field with Events.Timer_next -> timer.next <- value | Events.Timer_interval -> timer.interval <- value | Events.Timer_ticks -> timer.ticks <- value) | _ -> assert false);"
new="timer_set=(fun kind field value -> match kind with Timer timer -> R.set_timer timer field value | _ -> assert false);"
assert bridge.count(old)==1
bridge=bridge.replace(old,new)
old="entry_set=(fun entry field value -> match field with Events.Entry_mask -> entry.ev <- value | Events.Entry_data -> entry.data <- value | Events.Entry_last -> entry.last <- value | Events.Entry_generation -> entry.lastgen <- value);"
assert bridge.count(old)==1
bridge=bridge.replace(old,"entry_set=R.set_entry;")
assert bridge.count("refs=(fun object_ -> object_.refs);")==1
bridge=bridge.replace("refs=(fun object_ -> object_.refs);","refs=R.get_refs;")
Path(sys.argv[3]).write_text("(* Frozen production bindings with instrumented native resources. *)\nmodule R=Ocaml_kernel_events_reference\nopen R\nmodule Events=Kernel_events\n"+bridge)
