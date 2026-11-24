(* Standard-library operations and VFS observation only. Search_command is
   pure generated policy; its Cmd-dependent adapter is deliberately unused. *)
module P=Cmd_helpers
let strings={P.split=String.split_on_char;map_text=List.map;concat=String.concat;length_word=String.length;substring=String.sub;trim=String.trim;integer=int_of_string_opt}
let getenv=P.getenv
let lines=P.lines strings
let unlines=P.unlines strings
let starts_with=P.starts_with strings
let ends_with=P.ends_with strings
let drop=P.drop strings
let absolute=P.absolute(fun cwd path->Vfs.normalize ~cwd path)
let join=P.join strings
let has options key=P.has compare options key
let value options key=P.value (=) options key
let values options key=P.values List.filter_map (=) options key
let int_value options key ~default=P.int_value strings (=) options key default
let no_input()=Lwt.return P.no_input
let usage err name message code=Lwt.map(P.usage_return code)(err(P.usage_text name message))
type('n,'h)entry_operations={table:'n->'h option;snapshot:'h->(string*'n)list;sort:(string*'n)list->(string*'n)list}
let rec entries ops=function
|P.Entries_done values->values
|P.Entries_table(node,next)->entries ops(next(ops.table node))
|P.Entries_snapshot(table,next)->entries ops(next(ops.snapshot table))
|P.Entries_sort(values,next)->entries ops(next(ops.sort values))
let sorted_entries node=entries{
 table=(fun node->match node.Vfs.kind with Vfs.Dir table->Some table|_->None);
 snapshot=(fun table->Hashtbl.fold(fun key value acc->(key,value)::acc)table[]);
 sort=List.sort(P.compare_entry compare)}(P.entries_start node)
let is_binary text=Search_command.binary_test{Search_command.binary_size=String.length text;binary_code=(fun position->Char.code text.[position])}
