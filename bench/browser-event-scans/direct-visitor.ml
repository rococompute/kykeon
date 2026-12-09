let visit_table ops table address maximum counter () =
  let ops : (_, _, _, _, _, _) NativeBindings.effects = Gradual_rt.check ops in
  ops.iter table (fun entry -> sample ops counter address maximum entry ());
  !counter

let collect_table ops table address maximum () =
  visit_table ops table address maximum (ref zero) ()
