"""Project actual compiler callback expressions with their typed native leaves.

The generated callback code is kept verbatim. The fixture supplies only the
borrowed expansion view used by the isolated arithmetic observation boundary.
"""
import re
import textwrap
from command_dispatch_projection import parenthesized_end
BEGIN='(* BEGIN SOMA GENERATED SHELL PARSED INTERPRETER *)'
END='(* END SOMA GENERATED SHELL PARSED INTERPRETER *)'

def callbacks(source):
 fragment=source.split(BEGIN,1)[1].split(END,1)[0]
 implementation=fragment.split('    module Shell_parsed_bindings = struct\n',1)[1]
 native,program=implementation.split('\n    end\n',1)
 native=textwrap.dedent(native)
 program=textwrap.dedent(program.rsplit('\n  end in\n',1)[0])
 prefix,body=program.split('\nlet body =\n',1)
 getters={}
 for descriptor,local in re.findall(r'Soma_effect\.call_callback\s*\(\(Obj\.magic ([a-zA-Z_][a-zA-Z_0-9]*\b)\),\s*\(Obj\.magic \(\)\)\)[\s),]*\(fun ([a-zA-Z_][a-zA-Z_0-9]*)\s*->',body):
  getters[local]=descriptor
 cap=re.search(r'let cap = (.*?)\n\s*in\n\s*Soma_effect.call_callback',body,re.S)
 if cap is None:raise ValueError('missing checked shared capability preparation')
 prepared=cap[1]
 aliases=dict(re.findall(r'let (\w+) = (Obj\.magic [^\n]+) in',body[:cap.start()]))
 for local,expression in aliases.items():
  prepared=re.sub(r'\b'+re.escape(local)+r'\b',lambda _: '('+expression+')',prepared)
 for local,descriptor in getters.items():
  prepared=re.sub(r'\b'+re.escape(local)+r'\b',lambda _: '('+descriptor+' ())',prepared)
 matches=list(re.finditer(r'\(fun payload ->',body))
 if len(matches)!=2:raise ValueError('expected two checked substitution callbacks')
 expressions=[]
 for match in matches:
  end=parenthesized_end(body,match.start())
  expressions.append(body[match.end():end-1])
 def definition(name,arguments,expression,setup=''):
  bindings=''
  for local,descriptor in getters.items():
   if re.search(r'\b'+re.escape(local)+r'\b',expression):
    bindings+=' let '+local+' = '+descriptor+' () in\n'
  return 'let '+name+' '+arguments+' =\n'+bindings+setup+expression+'\n'
 # Keep all compiler-produced type/brand and primitive declarations. These
 # declarations are inert; neither checked interpreter initialization nor policy
 # is re-executed by this isolated callback projection.
 result='module Shell_parsed_bindings = struct\n'+native+'\nend\n'+prefix+'\nlet cap = '+prepared+'\n'
 result+=definition('command_callback','io0 out0 payload',expressions[0])
 setup=''' let views = { marked_view=(fun ?split:_ _ -> assert false);
 expand_view=(fun ?(glob=true) ?(split=true) ?pattern:_ word -> expand ~glob ~split word); word_view=(fun _ -> assert false);
 pattern_view=(fun _ -> assert false); value_view=(fun _ -> assert false) } in
'''
 result+=definition('arithmetic_callback','expand io0 out0 payload',expressions[1],setup)
 return 'module Parsed_callbacks = struct\n'+result+'\nend\nlet command_callback = Parsed_callbacks.command_callback\nlet arithmetic_callback = Parsed_callbacks.arithmetic_callback\n'