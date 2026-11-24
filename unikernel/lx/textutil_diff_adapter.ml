(* Array operations and unbounded stepping for Soma's Myers state machine. *)
module P = Textutil_diff
let native : P.text_intrinsics = {
  P.word=Fun.id; index=Fun.id; parse_int=int_of_string_opt; maximum_int=max_int;
  decimal=string_of_int; padded_decimal=(fun width value->Printf.sprintf "%*d" width value);
  substring=String.sub;
}
type ('keys,'vector) arrays = {
  key_length : 'keys -> int;
  key_equal : 'keys -> int -> 'keys -> int -> bool;
  key_sub : 'keys -> int -> int -> 'keys;
  vector_new : int -> 'vector;
  vector_get : 'vector -> int -> int;
  vector_set : 'vector -> int -> int -> unit;
  vector_sub : 'vector -> int -> int -> 'vector;
}
let arrays = {
  key_length=Array.length;key_equal=(fun a i b j -> a.(i) = b.(j));key_sub=Array.sub;
  vector_new=(fun count->Array.make count 0);vector_get=Array.get;
  vector_set=Array.set;vector_sub=Array.sub;
}
let run_with arrays a b =
  let rec loop = function
    | P.Diff_done edits -> edits
    | P.Diff_key_lengths (a,b,next) -> let n=arrays.key_length a and m=arrays.key_length b in loop(next n m)
    | P.Diff_key_equal(a,i,b,j,next) -> loop(next(arrays.key_equal a i b j))
    | P.Diff_key_slices(a,b,start,count_a,count_b,next) ->
      let a=arrays.key_sub a start count_a and b=arrays.key_sub b start count_b in loop(next a b)
    | P.Diff_vector_new(count,next) -> loop(next(arrays.vector_new count))
    | P.Diff_vector_get(vector,pos,next) -> loop(next(arrays.vector_get vector pos))
    | P.Diff_vector_set(vector,pos,value,next) -> arrays.vector_set vector pos value;loop next
    | P.Diff_vector_sub(vector,start,count,next) -> loop(next(arrays.vector_sub vector start count))
    | phase -> loop(P.myers_step native phase)
  in loop(P.myers_start a b ())
let myers a b = run_with arrays a b

let policy_block (os,ol,ns,nl) = {P.old_start=os;old_count=ol;new_start=ns;new_count=nl}
let native_block block = block.P.old_start,block.old_count,block.new_start,block.new_count
let blocks edits = List.map native_block (P.blocks edits)
let range_u = P.range_u native
let range_n = P.range_n native

type dfile = Soma_owned_a852fd965247713d503d7c9a0bcb8bd12b9edbb513a4f058e06dde128550e901.t = {label:string;lines:string array;missing_nl:bool;time:float}
type 'keys lines = {line_length:'keys->int;line_get:'keys->int->string}
let lines = {line_length=Array.length;line_get=Array.get}
let policy_file time file = {P.file_label=file.label;file_lines=file.lines;file_missing_newline=file.missing_nl;file_time=time}
let format_into output lines program =
  let rec loop = function
    |P.Format_done -> Buffer.contents output
    |P.Format_text(text,next) -> Buffer.add_string output text;loop next
    |P.Format_lengths(a,b,next) -> let na=lines.line_length a and nb=lines.line_length b in loop(next na nb)
    |P.Format_line(file,prefix,pos,next) ->
      let text=lines.line_get file.P.file_lines pos in
      let count=lines.line_length file.file_lines in
      Buffer.add_string output (P.line_text count file.file_missing_newline prefix pos text);loop next
    |phase -> loop(P.format_step native phase)
  in loop program
let format_normal_with lines a b blocks =
  format_into (Buffer.create 1024) lines (P.normal_start (policy_file "" a) (policy_file "" b) (List.map policy_block blocks))
let format_unified_with lines iso_time ~context a b blocks =
  let output=Buffer.create 1024 in
  (* The original header's format arguments evaluate the new timestamp first. *)
  let new_time=iso_time b.time in
  let old_time=iso_time a.time in
  format_into output lines (P.unified_start context (policy_file old_time a) (policy_file new_time b) (List.map policy_block blocks))
let format_normal = format_normal_with lines
let format_unified = format_unified_with lines
