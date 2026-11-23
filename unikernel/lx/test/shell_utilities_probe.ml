(* Only renderer hooks; both raw original and actual extracted bridge use the
   same facade. Default hooks are the unchanged checked production renderers. *)
let format_hook=ref Shell.printf_format
let escapes_hook=ref Shell.echo_escapes
let printf_format format arguments= !format_hook format arguments
let echo_escapes text= !escapes_hook text
(* A byte-read hook used only by a Weak probe during a later map callback.
   Both paths still execute the native String.get operation at each read. *)
let get_hook=ref(fun(_ : string)(_ : int)->())
module String=struct
 include String
 let get text index= !get_hook text index;Stdlib.String.get text index
end
module Adapter=struct
 include Shell_utilities_adapter
 let native_strings={native_strings with Shell_utilities.get=String.get}
end
