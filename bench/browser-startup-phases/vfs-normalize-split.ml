(* Reuse the exact component list when the native interpreter immediately
   splits the normalized string it just rendered. *)
let advance_native ops current =
  match current with
  | Normalize (cwd, path, next)
    when not (Gradual_rt.is_exc_value ops) && ops.lexical == native_lexical &&
         not (Gradual_rt.is_exc_value cwd || Gradual_rt.is_exc_value path) ->
    let absolute_path = absolute native_lexical.strings_for_path cwd path in
    let components = reverse (collect_components (native_lexical.split_on '/' absolute_path) []) in
    let full = "/" ^ String.concat "/" components in
    let request = next full in
    (match request with
     | Split (text, consume) when text == full -> consume components
     | _ -> request)
  | _ -> advance ops current
