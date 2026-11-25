from pathlib import Path
from tempfile import TemporaryDirectory
import os, re, shutil, subprocess, sys
root = Path('/home/zucc/rococompute')
lx = root/'agents/kernel-guest-services/kykeon/unikernel/lx'
switch = Path('/home/zucc/.opam/kykeon-host')
env = {**os.environ, 'PATH':str(switch/'bin')+':'+os.environ['PATH'], 'OCAMLRUNPARAM':'b'}
preflight = '--fixture-only' in sys.argv
folders = ('after-eighth-wave','next-integration','after-fifth-wave')
archives = []
for candidate in folders:
    directory = root/f'agents/{candidate}/kykeon/unikernel/_build/default/lx/test'
    if (directory/'shell_test_support.cmxa').exists() and (directory/'shell_test_support.cma').exists():
        archives.append(directory)
host = archives[0]
def verify(module, ext):
    path = host/f'{module}.{ext}'
    if path.exists():
        text=path.read_bytes()
        if text.startswith(b'# 1 "'):
            text=text.split(b'\n',1)[1]
        assert text==(lx/path.name).read_bytes(),path
for module in ('kernel_proc_layout','kernel_wait','kernel_wait_root','kernel_system','kernel_service_provider','kernel_syscall_dispatch','kernel_syscall_providers'):
    for ext in ('ml','mli'):
        verify(module,ext)
with TemporaryDirectory() as temporary:
    work = Path(temporary)
    def run(*args):
        subprocess.run(args,cwd=work,env=env,check=True)
    def copy(name):
        shutil.copy2(lx/name,work/Path(name).name)
    copy('test/kernel_guest_services_test.ml')
    for name in ('ocaml_kernel_wait_reference','kernel_wait_test','ocaml_kernel_system_reference','kernel_system_test'):
        copy('test/'+name+'.ml')
    run('python3',str(lx/'test/extract-wait-bindings.py'), str(lx/'kernel.ml'),'kernel_wait_production_bridge.ml')
    run('python3',str(lx/'test/extract-system-bindings.py'),str(lx/'kernel.ml'),
        str(lx/'kernel_syscall_dispatch.mli'),str(lx/'kernel_syscall_providers.mli'),'kernel_system_production.ml')
    artifacts = []
    host_obj=host/'.shell_test_support.objs'
    if preflight:
        (work/'kernel_guest_services.ml').write_text("""
let suspend (wait : (_,unit) Kernel_wait_root.labelled_wait) thread = wait thread (fun () -> None)
let system real clock timespec store_timespec store64 store32 clear available random poke uname
    (wait : (_,unit) Kernel_wait_root.labelled_wait) pause thread arg =
  snd Kernel_service_provider.make real clock timespec store_timespec store64 store32 clear available random poke uname
    (fun deadline -> wait ~deadline thread (fun () -> None)) pause arg
""")
        artifacts = ['kernel_guest_services.ml']
    else:
        for kind in ('callables','algebraic'):
            manifest = lx/f'kernel_guest_services_native_{kind}.manifest'
            if manifest.exists():
                for line in manifest.read_text().splitlines()[1:]:
                    fields = re.findall(r'"([^"]+)"',line)
                    if len(fields)==5:
                        name=fields[3]
                        if not (host_obj/'byte'/f'{Path(name).stem}.cmi').exists() and name not in artifacts:
                            copy(name)
                            artifacts.append(name)
        for name in ('kernel_guest_services_bindings.ml','kernel_guest_services.mli','kernel_guest_services.ml'):
            copy(name)
            artifacts.append(name)
    checks = [[*artifacts,'kernel_guest_services_test.ml']]
    if not preflight:
        def adapter(name):
            if (host_obj/'byte'/f'{name}.cmi').exists():
                return []
            copy('test/'+name+'.ml')
            return [name+'.ml']
        checks += [
          [*artifacts,'ocaml_kernel_system_reference.ml',*adapter('kernel_system_adapter'),
           'kernel_system_production.ml','kernel_system_test.ml'],
          [*artifacts,'ocaml_kernel_wait_reference.ml',*adapter('kernel_wait_adapter'),
           'kernel_wait_production_bridge.ml','kernel_wait_test.ml'],
        ]
    for byte in (True,False):
        command = ['ocamlfind','ocamlc' if byte else 'ocamlopt','-w','-a',
             '-I',str(host_obj/'byte'),'-package','lwt.unix,logs,re,digestif.ocaml,ptime,cstruct']
        if not byte:
            command += ['-I',str(host_obj/'native')]
        library = host/('shell_test_support.cma' if byte else 'shell_test_support.cmxa')
        compiled = set()
        for sources in checks:
            for source in sources:
                if source not in compiled:
                    run(*command,'-c',source)
                    compiled.add(source)
            objects = [Path(source).with_suffix('.cmo' if byte else '.cmx').name
                        for source in sources if source.endswith('.ml')]
            run(*command,'-linkpkg',str(library),*objects,'-o','test')
            run(*(['ocamlrun','./test'] if byte else ['./test']))
