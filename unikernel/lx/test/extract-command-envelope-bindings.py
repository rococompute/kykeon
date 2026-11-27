#!/usr/bin/env python3
"""Extract current exact prefix; observe leaves, replace only checked body dispatch."""
import markerless_projection
from pathlib import Path
import sys
import re

def instrument(text):
    text=re.sub(r'\b([A-Za-z_][A-Za-z_0-9]*)\.Soma_algebraic_[0-9a-f]{64}\.state\.State\.state_(cwd|env)\b',
                lambda m:'(Observed.'+m[2]+' '+m[1]+')',text)
    text=text.replace('io.state.State.state_cwd','(Observed.cwd io)').replace('io.state.State.state_env','(Observed.env io)').replace('io.piped','(Observed.piped io)')
    text=text.replace('out.o','(Observed.output out)').replace('out.e','(Observed.error out)')
    text=text.replace('fun (_,out)->out.e','fun (_,out)->(Observed.error out)')
    text=text.replace('match node.kind with','match Observed.kind node with')
    text=text.replace('Some { kind = Builtin b; _ } when String.contains name \'/\' -> b | _ -> Filename.basename name','Some node -> (match Observed.kind node with Builtin b when String.contains name \'/\' -> b | _ -> Filename.basename name) | _ -> Filename.basename name')
    if 'BEGIN SOMA GENERATED SHELL COMMAND RUNTIME ASSEMBLY' in text:
        return text
    text=text.replace("Shell_command_envelope_provider.names String.contains",
                      "Shell_command_envelope_provider.names_with Observed.cwd Observed.kind String.contains")
    text=text.replace("Shell_command_envelope_provider.make_context_defaults\n",
                      "Shell_command_envelope_provider.contexts_with Observed.piped Observed.error Observed.output Observed.env Observed.cwd\n")
    return text

def path_assembly(source):
 # Copy the complete actual root when it owns the path factory. The fixture
 # observes only its native leaf fields and lookup, retaining all Source wiring.
 begin='(* BEGIN SOMA GENERATED SHELL SCOPE ASSEMBLY *)'
 end='(* END SOMA GENERATED SHELL SCOPE ASSEMBLY *)'
 if begin in source or end in source:
  if source.count(begin)!=1 or source.count(end)!=1:
   raise ValueError('expected one complete checked Shell scope assembly')
  fragment=source.split(begin,1)[1].split(end,1)[0].lstrip('\n')
  if not fragment.startswith('let (scope_canonical, (scope_native,'):
   raise ValueError('unexpected checked Shell scope export')
  return fragment
 start=source.index('let scope_path_factory =')
 return source[start:source.index('let scope_source_effects io',start)]

if __name__=='__main__':
 source=markerless_projection.read_source(Path(sys.argv[1]))
 if 'BEGIN SOMA GENERATED SHELL COMMAND DISPATCH' in source:
  import re
  from command_dispatch_projection import BEGIN,END,parenthesized_end
  from command_runtime_projection import BEGIN as RUNTIME_BEGIN
  start=source.index(RUNTIME_BEGIN) if RUNTIME_BEGIN in source else source.index('let command_name_native =')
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
  path=path_assembly(source)
  text+='\nlet command, _ = Shell_mutual_entry.bind_entries command_body (fun _ _ _ _ _ _ -> assert false)\n'
  leaves=''
  if RUNTIME_BEGIN in source:
   leaves="""module Native_envelope_provider=Shell_command_envelope_provider
module Shell_command_envelope_provider=struct
 include Native_envelope_provider
 let names=Native_envelope_provider.names_with Observed.cwd Observed.kind
 let make_context_defaults=Native_envelope_provider.contexts_with Observed.piped Observed.error Observed.output Observed.env Observed.cwd
end
"""
  Path(sys.argv[2]).write_text('open Lwt.Infix\nopen Shell\nopen Ocaml_shell_command_envelope_reference\n'+instrument(path)+leaves+instrument(text))
  raise SystemExit(0)
 start=source.index('let command_name_native =')
 end=source.index('      | Command.Builtin_true ->',start)
 text=source[start:end]
 # PATH lookup was independently migrated before this envelope. Include its
 # exact current primitive dictionary, retaining the same observed leaves.
 path=path_assembly(source)
 text=text.replace('      match Command.classify (fun () -> path_lookup "jj" <> None) name args with','      let selected=Command.classify (fun () -> path_lookup "jj" <> None) name args in\n      dispatch io argv name args selected ctx fail stdin out)')
 if "let command_body command run_script " in text:
  text += "\nlet command, _ = Shell_mutual_entry.bind_entries command_body (fun _ _ _ _ _ _ -> assert false)\n"
 Path(sys.argv[2]).write_text('(* Current production prefix and PATH primitive dictionary; body dispatch is observed. *)\nopen Lwt.Infix\nopen Shell\nopen Ocaml_shell_command_envelope_reference\n'+instrument(path)+instrument(text))
