"""Validate concrete production wiring before instantiating boxed leaf fixtures.

The complete actual root has a separate native/bytecode suite. Older system and
futex models use different thread/wakeup types, so they retain the byte-exact
original applications around the current checked generic providers.
"""
import markerless_projection
from pathlib import Path
import re

BEGIN='(* BEGIN SOMA GENERATED KERNEL SYSCALL EFFECTS ASSEMBLY *)'
END='(* END SOMA GENERATED KERNEL SYSCALL EFFECTS ASSEMBLY *)'

def typed_identity_getter(code,target):
    # Accept only the compiler's complete, type-preserving borrowed getter.
    code=' '.join(code.split())
    match=re.fullmatch(r'let \w+ : \(unit\) -> \((.+)\) = fun a0 -> '
                      r'\(\(fun \(value : (.+)\) -> value\) '+re.escape(target)+r'\)',code)
    return match is not None and match[1]==match[2]

def boxed_source(source, component):
    if BEGIN not in source:
        return source
    if source.count(BEGIN)!=1 or source.count(END)!=1:
        raise ValueError('expected complete concrete syscall effects root')
    root=source.split(BEGIN,1)[1].split(END,1)[0]
    normalized=' '.join(root.split())
    paths={
      'system':['real_s','mono_ns','ts_ns','write_ts','Guest.set_u64','Guest.set_u32',
                'Guest.memset','Mem.total_free','Mirage_crypto_rng.generate','Guest.poke',
                'uname_buf','wait_until','Lwt.pause'],
      'futex':['Guest.get_u32','ts_ns','mono_ns','real_s','Guest.tr','Hashtbl.find_opt',
               'Hashtbl.replace','Hashtbl.remove','futexes','set_wait_interrupt','deliverable',
               'futex_wake','Lwt.wait','Lwt.map','sleep_ns','Lwt.pick','Lwt.return','Lwt.map',
               'Lwt.wakeup_later','Stdlib.( == )']}
    def binding(name,target):
        marker='(* native kernel_syscall_effects_root_primitives.'+name+' *)'
        if root.count(marker)!=1:raise ValueError('expected unique native getter: '+name)
        code=root.split(marker,1)[1].split('\n\n',1)[0]
        if not (typed_identity_getter(code,target) or re.search(r'=\s*fun a0 -> '+re.escape(target)+r'\s*$',code)):
            raise ValueError('native getter target changed: '+name)
        uses=re.findall(r'Soma_effect.call_callback \(\(Obj.magic '+name+
          r'\), \(Obj.magic \(\)\)\)\), \(fun (\w+) ->',normalized)
        if len(uses)!=1:raise ValueError('expected checked getter preparation: '+name)
        return uses[0]
    if component=='logging':
        for name,logger,result in [('path','Log.info','path_log'),('unsupported','Log.warn','unsupported_log')]:
            entry=binding('log_'+name,'Kernel_runtime_logging.log_'+name)
            log=binding('logger_'+name,logger)
            if 'let '+result+' = Obj.magic '+entry+' '+log+' in 'not in normalized:
                raise ValueError('concrete syscall logger preparation changed: '+name)
    else:
        entry=binding(component+'_entry','Kernel_guest_services.'+component)
        arguments=[binding(component+'_entry_a'+str(i),target)for i,target in enumerate(paths[component])]
        application='Obj.magic '+entry+' '+' '.join(arguments)
        if 'let '+component+' = '+application+' in 'not in normalized:
            raise ValueError('complete concrete provider application changed: '+component)
    frozen=markerless_projection.read_source(Path(__file__).with_name('ocaml_kernel_syscall_effects_root_original.txt'))
    if not frozen.startswith('module Events = Kernel_events\n'):
        raise ValueError('unexpected frozen syscall assembly')
    return frozen
