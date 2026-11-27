import markerless_projection
from pathlib import Path
import sys
source=markerless_projection.read_source(Path(sys.argv[1])).replace("module D=Textutil_diff_adapter","module D=Textutil_diff_native_probe.D")
prefix="module Cmd=Textutil_diff_native_probe.Cmd\nmodule Array=Textutil_diff_native_probe.Array\nmodule List=Textutil_diff_native_probe.List\n"
if len(sys.argv)>3:
    source=source.replace("Textutil_diff_native_probe.D","Textutil_diff_native_probe.Generated")
    generated=markerless_projection.read_source(Path(sys.argv[3]))
    start=generated.index("let native_policy_block ")
    end=generated.index("(** val soma_main",start)
    # Replay the checked generated helper bodies, with only their primitive
    # dependencies instrumented. Their types remain the production types.
    prefix+="""module NativeSource=struct
open Textutil_diff_command
module H=Textutil_diff_native_probe
module Soma_effect=struct
 include Soma_effect
 let[@inline never] run_list_map mapper items=H.List.map mapper items
 let list_map(mapper,items)()=run_list_map mapper items
end
let has(opts,key)=H.Cmd.has opts key
let int_value(opts,(key,default))=H.Cmd.int_value opts key ~default
let values(opts,key)=H.Cmd.values opts key
let vector_word_size=H.Array.length
let mapi(mapper,items)=H.Array.mapi mapper items
let myers(a,b)=H.Generated.myers a b
let blocks=H.Generated.blocks
let slice(items,(start,count))=H.Array.sub items start count
let all(predicate,items)=H.Array.for_all predicate items
let format_normal(a,(b,blocks))=H.Generated.format_normal a b blocks
let format_unified(iso_time,(context,(a,(b,blocks))))=H.Generated.format_unified iso_time ~context a b blocks
"""+generated[start:end]+"end\nmodule P=struct include Textutil_diff_command include NativeSource end\n"
    source=source.replace("module P=Textutil_diff_command\n","")
Path(sys.argv[2]).write_text(prefix+source)
