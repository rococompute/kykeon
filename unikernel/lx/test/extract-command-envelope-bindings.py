#!/usr/bin/env python3
"""Extract current exact prefix; observe leaves, replace only checked body dispatch."""
from pathlib import Path
import sys

def instrument(text):
    text=text.replace('io.state.State.state_cwd','(Observed.cwd io)').replace('io.state.State.state_env','(Observed.env io)').replace('io.piped','(Observed.piped io)')
    text=text.replace('out.o','(Observed.output out)').replace('out.e','(Observed.error out)')
    text=text.replace('fun (_,out)->out.e','fun (_,out)->(Observed.error out)')
    text=text.replace('match node.kind with','match Observed.kind node with')
    text=text.replace('Some { kind = Builtin b; _ } when String.contains name \'/\' -> b | _ -> Filename.basename name','Some node -> (match Observed.kind node with Builtin b when String.contains name \'/\' -> b | _ -> Filename.basename name) | _ -> Filename.basename name')
    text=text.replace("Shell_command_envelope_provider.names String.contains",
                      "Shell_command_envelope_provider.names_with Observed.cwd Observed.kind String.contains")
    text=text.replace("Shell_command_envelope_provider.make_context_defaults\n",
                      "Shell_command_envelope_provider.contexts_with Observed.piped Observed.error Observed.output Observed.env Observed.cwd\n")
    return text

if __name__=='__main__':
 source=Path(sys.argv[1]).read_text()
 start=source.index('let command_name_native =')
 direct = "      Command.run_direct "
 if direct in source[start:]:
  end = source.index(direct,start)
  text = source[start:end] + "      dispatch io argv name args kind ctx fail stdin out)"
 else:
  end = source.index('      | Command.Builtin_true ->',start)
  text = source[start:end]
 # PATH lookup was independently migrated before this envelope. Include its
 # exact current primitive dictionary, retaining the same observed leaves.
 path_start=source.index('let scope_path_factory =')
 path_end=source.index('let scope_source_effects io',path_start)
 path=source[path_start:path_end]
 text=text.replace('      match Command.classify (fun () -> path_lookup "jj" <> None) name args with','      let selected=Command.classify (fun () -> path_lookup "jj" <> None) name args in\n      dispatch io argv name args selected ctx fail stdin out)')
 Path(sys.argv[2]).write_text('(* Current production prefix and PATH primitive dictionary; body dispatch is observed. *)\nopen Lwt.Infix\nopen Shell\nopen Ocaml_shell_command_envelope_reference\n'+instrument(path)+instrument(text))
