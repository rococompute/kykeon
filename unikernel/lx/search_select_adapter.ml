(* Glob and platform path primitives; ignore/glob precedence is generated. *)
module P = Search_select
let intrinsics : P.selection_intrinsics = {
  P.native_glob=(fun slash icase pattern path->Glob.matches ~slash ~icase pattern path);
  native_basename=Filename.basename;
}
let ignore_verdict_with native rules ~rel ~is_dir = P.ignore_verdict native rules rel is_dir
let file_ok_with native rules wanted excluded rel = P.file_ok native rules wanted excluded rel
let dir_ok_with native rules rel = P.dir_ok native rules rel
let grep_file_ok_with native included excluded name = P.grep_file_ok native included excluded name
let grep_directory_excluded_with native excluded name = P.grep_directory_excluded native excluded name

let ignore_verdict = ignore_verdict_with intrinsics
let file_ok = file_ok_with intrinsics
let dir_ok = dir_ok_with intrinsics
let grep_file_ok = grep_file_ok_with intrinsics
let grep_directory_excluded = grep_directory_excluded_with intrinsics
