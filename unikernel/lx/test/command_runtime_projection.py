"""Copy actual compiled runtime dictionaries with their typed native getters.

Only erasure casts are removed: the smaller model uses the very same native
ABI for these IO-independent dictionaries. Leaf rewrites expose primitive
observations; constructor applications, literals and closed factories are
copied from the current full production assembly.
"""
import re
BEGIN='(* BEGIN SOMA GENERATED SHELL COMMAND RUNTIME ASSEMBLY *)'
END='(* END SOMA GENERATED SHELL COMMAND RUNTIME ASSEMBLY *)'

def root_fragment(source):
    if source.count(BEGIN)!=1 or source.count(END)!=1:
        raise ValueError('expected one complete checked command runtime root')
    root=source.split(BEGIN,1)[1].split(END,1)[0]
    if not root.lstrip().startswith('let (consumable,') or not root.rstrip().endswith('Checked.body'):
        raise ValueError('unexpected complete runtime export')
    return root

def dictionaries(source,components,leaf_rewrites=()):
    root=root_fragment(source);normalized=' '.join(root.split())
    uses=re.findall(r'Soma_effect.call_callback \(\(Obj.magic (\w+)\), \(Obj.magic \(\)\)\)\), \(fun (\w+) ->',normalized)
    by_value={value:name for name,value in uses}
    declarations={}
    for name,definition in re.findall(r'\(\* native shell_command_runtime_root_primitives\.(\w+) \*\)(.*?)(?=\n\s*\n)',root,re.S):
        match=re.search(r'\blet (\w+)\s*:',definition)
        if match is None:raise ValueError('missing typed native getter: '+name)
        if name in declarations:raise ValueError('duplicate native getter: '+name)
        declarations[name]=(match[1],definition.strip())
    required={};constructors=[]
    for component,public in components:
        matches=re.findall(r'\blet ('+re.escape(component)+r'\d*) = (.*?) in ',normalized)
        if len(matches)!=1:raise ValueError('expected unique compiled constructor: '+component)
        _,expression=matches[0]
        expression=expression.replace('Obj.magic ','')
        identifiers=set(re.findall(r'\b[A-Za-z_][A-Za-z_0-9]*\b',expression))
        for value in identifiers:
            if value in by_value:required[value]=(by_value[value],True)
            elif value in declarations:required[value]=(value,False)
            else:raise ValueError('unresolved compiled dictionary input: '+value)
        constructors.append('let '+public+' = '+expression+'\n')
    names=sorted({name for name,_ in required.values()})
    code='module Command_runtime_leaves=struct\n'+'\n\n'.join(declarations[name][1]for name in names)+'\nend\n'
    for before,after in leaf_rewrites:code=code.replace(before,after)
    for value,(name,called)in sorted(required.items()):
        code+='let '+value+' = Command_runtime_leaves.'+declarations[name][0]+(' ()'if called else '')+'\n'
    return code+''.join(constructors)
