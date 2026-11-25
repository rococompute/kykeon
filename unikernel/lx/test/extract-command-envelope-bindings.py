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
 if 'BEGIN SOMA GENERATED SHELL COMMAND DISPATCH' in source:
  import re
  from command_dispatch_projection import BEGIN,END,parenthesized_end
  start=source.index('let command_name_native =')
  end=source.index(END,start)+len(END)
  text=source[start:end]
  first=text.index('(match selected with')
  last=parenthesized_end(text,first)
  # Observe the exact checked envelope/classifier/context prefix. Only the
  # body boundary is replaced, just as in the frozen pre-migration fixture.
  observed='(dispatch io0 argv name args selected ctx (fun message -> fail (Uint63.of_int (1)) message) stdin out0)'
  text=text[:first]+observed+text[last:]
  schema=r'(\b[a-zA-Z_][a-zA-Z_0-9]*)\.Soma_algebraic_[0-9a-f]{64}\.(o|e)\b'
  text=re.sub(schema,lambda m:'(Observed.'+('output' if m[2]=='o' else 'error')+' '+m[1]+')',text)
  path_start=source.index('let scope_path_factory =')
  path_end=source.index('let scope_source_effects io',path_start)
  path=source[path_start:path_end]
  text+='\nlet command, _ = Shell_mutual_entry.bind_entries command_body (fun _ _ _ _ _ _ -> assert false)\n'
  Path(sys.argv[2]).write_text('open Lwt.Infix\nopen Shell\nopen Ocaml_shell_command_envelope_reference\n'+instrument(path)+instrument(text))
  raise SystemExit(0)
 start=source.index('let command_name_native =')
 end=source.index('      | Command.Builtin_true ->',start)
 text=source[start:end]
 # PATH lookup was independently migrated before this envelope. Include its
 # exact current primitive dictionary, retaining the same observed leaves.
 path_start=source.index('let scope_path_factory =')
 path_end=source.index('let scope_source_effects io',path_start)
 path=source[path_start:path_end]
 text=text.replace('      match Command.classify (fun () -> path_lookup "jj" <> None) name args with','      let selected=Command.classify (fun () -> path_lookup "jj" <> None) name args in\n      dispatch io argv name args selected ctx fail stdin out)')
 if "let command_body command run_script " in text:
  text += "\nlet command, _ = Shell_mutual_entry.bind_entries command_body (fun _ _ _ _ _ _ -> assert false)\n"
 Path(sys.argv[2]).write_text('(* Current production prefix and PATH primitive dictionary; body dispatch is observed. *)\nopen Lwt.Infix\nopen Shell\nopen Ocaml_shell_command_envelope_reference\n'+instrument(path)+instrument(text))
