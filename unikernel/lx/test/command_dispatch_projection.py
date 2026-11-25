"""Project exact compiler-produced command arms into frozen primitive models.

Branch expressions are copied verbatim from the production Shell unit. Only
native leaf bindings and model record names are instrumented, as with the
old handwritten-arm extractors. No command policy is reconstructed here.
"""
import re
import textwrap

BEGIN='(* BEGIN SOMA GENERATED SHELL COMMAND DISPATCH *)'
END='(* END SOMA GENERATED SHELL COMMAND DISPATCH *)'

class Dispatcher:
 def __init__(self,source):
  if source.count(BEGIN)!=1 or source.count(END)!=1:raise ValueError('missing unique checked dispatcher')
  self.fragment=source.split(BEGIN,1)[1].split(END,1)[0]
  start=self.fragment.index('    module Shell_command_dispatch_bindings = struct\n')
  native=self.fragment[start:].split('\n',1)[1].split('\n    end\n',1)[0]
  native=textwrap.dedent(native)
  self.declarations={}
  self.descriptors={}
  for m in re.finditer(r'\(\* native shell_command_dispatch_primitives\.([a-z_]+) \*\)\n(.*?)(?=\n\n\(\* native|\Z)',native,re.S):
   name,code=m.groups();symbol=re.search(r'^let (soma_native_[a-z0-9_]+)\s*:',code,re.M)
   if symbol is None:raise ValueError('unexpected native descriptor: '+name)
   self.declarations[name]=(symbol[1],code)
  program=textwrap.dedent(self.fragment.split('\n    end\n',1)[1].rsplit('\n  end in\n',1)[0])
  for name,symbol in re.findall(r'^let ([a-zA-Z_][a-zA-Z_0-9]*) = Shell_command_dispatch_bindings\.(soma_native_[a-z0-9_]+)$',program,re.M):
   candidates=[key for key,(encoded,_)in self.declarations.items()if encoded==symbol]
   if candidates:self.descriptors[name]=candidates[0]
  self.unit={}
  for m in re.finditer(r'Soma_effect\.call_callback\s*\(\(Obj\.magic ([a-zA-Z_][a-zA-Z_0-9]*\b)\),\s*\(Obj\.magic \(\)\)\)[\s),]*\(fun ([a-zA-Z_][a-zA-Z_0-9]*)\s*->',program):
   descriptor,local=m.groups()
   if descriptor in self.descriptors:self.unit[local]=self.descriptors[descriptor]
  self.aliases={}
  for m in re.finditer(r'^    let ([a-zA-Z_][a-zA-Z_0-9]*) = (Obj\.magic [^\n]+) in$',program,re.M):self.aliases[m[1]]=m[2]
  matches=list(re.finditer(r'^        \| Shell_command\.Builtin_([a-z_0-9]+) ->',program,re.M))
  self.arms={}
  for i,m in enumerate(matches[:-1]):self.arms[m[1]]=program[m.end():matches[i+1].start()].rstrip()
  pure=re.search(r'^let returned value =\n  value\n',program,re.M)
  if pure is None:raise ValueError('missing checked return-position helper')
  self.returned=pure[0]
  failure=re.search(r'^    let fail = .*?(?=\n    let ctx =)',program,re.M|re.S)
  if failure is None:raise ValueError('missing checked failure continuation')
  self.failure=failure[0]


 def projected(self,cases,model=None,leaf_rewrites=(),extra_text=""):
  arms={case:self.arms[case]for case in cases}
  declarations=set();definitions={};active=set();local=set()
  def need(name):
   if name in definitions:return
   if name in active:raise ValueError('cyclic projected native binding: '+name)
   active.add(name)
   if name in self.unit:
    key=self.unit[name];declarations.add(key)
    if re.search(r"'[a-z][a-z0-9_]*",self.declarations[key][1].split('=',1)[0]):local.add(name)
    definitions[name]='Raw_dispatch.'+self.declarations[key][0]+' ()'
   elif name in self.aliases:
    expression=self.aliases[name]
    for token in re.findall(r'\b[a-zA-Z_][a-zA-Z_0-9]*\b',expression):
     if token!=name and(token in self.unit or token in self.aliases or token in self.descriptors):need(token)
    if any(token in local for token in re.findall(r"\b[a-zA-Z_][a-zA-Z_0-9]*\b",expression)):local.add(name)
    definitions[name]=expression
   elif name in self.descriptors:
    key=self.descriptors[name];declarations.add(key);definitions[name]='Raw_dispatch.'+self.declarations[key][0]
   else:raise ValueError('unknown projected binding: '+name)
   active.remove(name)
  text='\n'.join(arms.values())+'\n'+extra_text
  for token in re.findall(r'\b[a-zA-Z_][a-zA-Z_0-9]*\b',text):
   if token in self.unit or token in self.aliases or token in self.descriptors:need(token)
  code='\n\n'.join(self.declarations[name][1]for name in sorted(declarations))
  if model:
   # The frozen clock/line models expose the same two output fields and an
   # opaque owner. Types and field qualifications change together; no casts.
   code=re.sub(r'Soma_algebraic_[0-9a-f]{64}\.(io|out|o|e)\b',lambda m:model+'.'+m[1],code)
  for before,after in leaf_rewrites:code=code.replace(before,after)
  prelude='module Raw_dispatch = struct\n'+code+'\nend\n'
  prelude+=''.join('let '+name+' = '+expression+'\n'for name,expression in definitions.items() if name not in local)
  local_prelude=''.join(' let '+name+' = '+expression+' in\n'for name,expression in definitions.items() if name in local)
  if re.search(r'\breturned\b',text):prelude+=self.returned
  branches=''.join(' | Shell_command.Builtin_'+case+' ->'+arm+'\n'for case,arm in arms.items())
  return prelude,local_prelude,branches


def parenthesized_end(text,start):
 """Find an OCaml expression boundary without touching its policy tokens."""
 if text[start]!='(':raise ValueError('expected parenthesized expression')
 depth=0;comment=0;quoted=False;i=start
 while i<len(text):
  pair=text[i:i+2]
  if comment:
   if pair=='(*':comment+=1;i+=2;continue
   if pair=='*)':comment-=1;i+=2;continue
  elif quoted:
   if text[i]=='\\':i+=2;continue
   if text[i]=='"':quoted=False
  elif pair=='(*':comment=1;i+=2;continue
  elif text[i]=='"':quoted=True
  elif text[i]=='(':depth+=1
  elif text[i]==')':
   depth-=1
   if depth==0:return i+1
  i+=1
 raise ValueError('unterminated checked dispatcher expression')
