module Raw=Cmd
exception Injected of int
let events:(string*string*int option)list ref=ref[]
let keys:string list ref=ref[]
let calls=ref 0
let fault=ref max_int
let labels:string list option ref=ref None
let raised:exn option ref=ref None
let during:(unit->unit)ref=ref(fun()->())
let observe name key default=
 incr calls;events:=(name,key,default)::!events;keys:=key::!keys;
 (!during)();
 if !calls = !fault then(let error=Injected !calls in raised:=Some error;raise error)
module Cmd=struct
 include Cmd
 let has opts key=observe"has"key None;Raw.has opts key
 let int_value opts key ~default=observe"int"key(Some default);Raw.int_value opts key ~default
 let values opts key=observe"values"key None;match !labels with Some labels->labels|None->Raw.values opts key
end
let reset()=events:=[];keys:=[];calls:=0;fault:=max_int;labels:=None;raised:=None;during:=(fun()->())

module Raw_array=Array
module Raw_list=List
module Raw_diff=Textutil_diff_adapter
let effects:string list ref=ref[]
let key_arrays:(string list*string list)list ref=ref[]
let count=ref 0
let fault_at=ref max_int
let on_step:(string->unit)ref=ref(fun _->())
let step name=incr count;effects:=name::!effects;(!on_step)name;
 if !count= !fault_at then let error=Injected !count in raised:=Some error;raise error
module Array=struct
 include Array
 let length array=step"length";Raw_array.length array
 let mapi f array=step"mapi";Raw_array.mapi(fun index line->step("line:"^string_of_int index);let value=f index line in step"mapped-line";value)array
 let sub array start count=step"slice";Raw_array.sub array start count
 let for_all f array=step"all";Raw_array.for_all(fun text->step"blank-line";f text)array
end
module List=struct
 include List
 let map f values=step"map";Raw_list.map(fun value->step"map-item";f value)values
end
let skip_format=ref false
module type Diff = sig
  val myers : string array -> string array -> Textutil_diff.edit list
  val blocks : Textutil_diff.edit list -> (int*int*int*int) list
  val format_unified :
    (float -> string) -> context:int -> Raw_diff.dfile -> Raw_diff.dfile ->
    (int*int*int*int) list -> string
  val format_normal : Raw_diff.dfile -> Raw_diff.dfile -> (int*int*int*int) list -> string
end
module Instrument (Diff : Diff) = struct
 include Textutil_diff_adapter
 let myers a b=step"myers";key_arrays:=(Raw_array.to_list a,Raw_array.to_list b)::!key_arrays;Diff.myers a b
 let blocks edits=step"blocks";Diff.blocks edits
 let format_unified iso_time ~context a b blocks=step"unified";if !skip_format then ""else Diff.format_unified iso_time ~context a b blocks
 let format_normal a b blocks=step"normal";if !skip_format then ""else Diff.format_normal a b blocks
end
module D = Instrument (Raw_diff)
module Generated = Instrument (struct
  let myers = Textutil_diff.myers
  let blocks = Textutil_diff.native_blocks
  let format_normal = Textutil_diff_format.format_normal
  let format_unified iso_time ~context a b blocks =
    Textutil_diff_format.format_unified iso_time context a b blocks
end)
let reset_effects()=effects:=[];key_arrays:=[];count:=0;fault_at:=max_int;on_step:=(fun _->());raised:=None
let original_reset=reset
let reset()=original_reset();reset_effects()
let weak_slots:Obj.t Weak.t array ref=ref[||]
let weak_states:(string*bool list)list ref=ref[]
let watch values=
 weak_slots:=Raw_array.of_list(Raw_list.map(fun value->let weak=Weak.create 1 in Weak.set weak 0(Some value);weak)values);
 weak_states:=[];
 on_step:=(fun name->Gc.full_major();Gc.full_major();weak_states:=(name,Raw_array.to_list(Raw_array.map(fun weak->Weak.check weak 0)!weak_slots))::!weak_states)
