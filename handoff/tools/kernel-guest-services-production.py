from pathlib import Path
from tempfile import TemporaryDirectory
import os, re, shutil, subprocess
root=Path('/home/zucc/rococompute')
lx=root/'agents/kernel-guest-services/kykeon/unikernel/lx'
caches=sorted((root/'.coordination').glob('lx-production-typecheck.*'),key=lambda p:p.stat().st_mtime,reverse=True)
root_types=next(p/'_build/default/.lx.objs/byte' for p in caches
                if all((p/'_build/default/.lx.objs/byte'/f'lx__{module}.cmi').exists()
                       for module in ('Kernel_machine_provider','Kernel_exec_elf','Kernel_image_provider','Kernel_shared_maps')))
switch=Path('/home/zucc/.opam/kykeon-host')
env={**os.environ,'PATH':str(switch/'bin')+':'+os.environ['PATH']}
with TemporaryDirectory() as temporary:
    work=Path(temporary)
    command=['ocamlfind','ocamlc','-w','-a','-package','lwt,unix,cstruct,fmt,logs,ipaddr,ptime,re,digestif',
             '-I',str(root_types),'-open','Lx']
    def compile(name,output=None):
        shutil.copy2(lx/name,work/name)
        extra=['-o',output] if output else []
        subprocess.run([*command,'-c',*extra,name],cwd=work,env=env,check=True)
    modules=['kernel_guest_services']
    for module in modules:
        for kind in ('callables','algebraic'):
            path=lx/f'{module}_native_{kind}.manifest'
            if path.exists():
                for line in path.read_text().splitlines()[1:]:
                    later=re.findall(r'"([^"]+)"',line)
                    if len(later)==5:
                        name=later[3]
                        if not (root_types/f'lx__{name[0].upper()}{Path(name[1:]).stem}.cmi').exists():
                            compile(name)
        compile(f'{module}_bindings.ml')
        compile(f'{module}.mli')
        compile(f'{module}.ml')
    compile('kernel.ml','lx__Kernel.cmo')
    print('The actual production kernel and checked system/wait/futex service providers typecheck against',root_types)
