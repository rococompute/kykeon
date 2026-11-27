#!/usr/bin/env python3
"""Audit registered Soma receipts and count authenticated production OCaml.

A generated region is excluded only after its renderer validates all Source
and product hashes and reproduces the tracked text exactly. Historical reports
in build/ are not extraction receipts and are never silently counted as such.
"""
from __future__ import annotations
import hashlib
import importlib.util
import json
from pathlib import Path
import subprocess

ROOT=Path(__file__).resolve().parents[1]

def load(name,path):
 spec=importlib.util.spec_from_file_location(name,path)
 module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
 return module

def verified_policy_trust(generator,root,module,receipt):
 policy=generator.RECORD_VIEW_POLICIES.get(module)
 dependencies=receipt.get('verified_policy_dependencies',{})
 if policy is not None:
  parent=json.loads((root/'build'/('soma-'+policy+'.json')).read_text())
  expected={policy:{'source':parent['source'],'properties':parent['properties'],
   'assumptions':parent['assumptions'],'interface':parent['products'][generator.MODULES[policy][0]+'.mli']}}
  parent_required=generator.MODULES[policy][1]|generator.INVARIANT_PROPERTIES.get(policy,set())
  if (dependencies!=expected or set(parent['properties'])!=parent_required or
    set(parent['assumptions'])-generator.MODULES[policy][2]):
   raise ValueError('verified policy dependency audit differs: '+module)
 elif dependencies:
  raise ValueError('unexpected verified policy dependency: '+module)
 return set(parent['assumptions'])if policy is not None else set()

def audit(root=ROOT, *, details=None):
 generator=load('kykeon_generation',root/'soma/generate-allocator.py')
 sources=products=contracts=0
 whole_products={}
 for module,(_,required,trusted)in generator.MODULES.items():
  invariants=generator.INVARIANT_PROPERTIES.get(module,set())
  required=required|invariants
  receipt=json.loads((root/'build'/('soma-'+module+'.json')).read_text())
  if invariants and (receipt.get('invariant_count')!=len(invariants)or
    receipt.get('invariants')!={name:receipt['properties'].get(name)for name in invariants}):
   raise ValueError('registered invariant audit differs: '+module)
  trusted=trusted|verified_policy_trust(generator,root,module,receipt)
  if set(receipt['properties'])!=required or set(receipt['assumptions'])-trusted:
   raise ValueError('registered proof/assumption audit differs: '+module)
  for section,base in [('source',root/'soma'),('products',root/'unikernel/lx')]:
   for name,digest in receipt[section].items():
    if Path(name).name!=name or hashlib.sha256((base/name).read_bytes()).hexdigest()!=digest:
     raise ValueError(f'{module}: stale {section}: {name}')
  for name,digest in receipt['products'].items():
   if name in whole_products and whole_products[name]!=digest:
    raise ValueError('authenticated product disagreement: '+name)
   whole_products[name]=digest
  sources+=len(receipt['source']);products+=len(receipt['products']);contracts+=len(receipt['properties'])
 shell=(root/'unikernel/lx/shell.ml').read_text()
 storage_types=load('kykeon_storage_types_render',root/'soma/render-public-storage-types.py')
 storage_fragments=storage_types.audited_fragments(root)
 if storage_types.rendered('shell',shell,storage_fragments['shell'])!=shell:
  raise ValueError('tracked public VFS type equations differ from authenticated Source')
 entry=load('kykeon_entry_root_render',root/'soma/render-shell-entry.py')
 if entry.rendered(shell,entry.audited_fragment(root))!=shell:
  raise ValueError('tracked Shell entry assembly differs from authenticated Source')
 predicates=load('kykeon_predicate_root_render',root/'soma/render-shell-predicates.py')
 if predicates.rendered(shell,predicates.audited_fragments(root))!=shell:
  raise ValueError('tracked Shell predicate bindings differ from authenticated Source')
 header=load('kykeon_shell_header_render',root/'soma/render-shell-header.py')
 if header.rendered(shell,header.audited_fragment(root))!=shell:
  raise ValueError('tracked Shell public header differs from authenticated Source')
 output_bindings=load('kykeon_output_bindings_render',root/'soma/render-shell-output-bindings.py')
 if output_bindings.rendered(shell,output_bindings.audited_fragments(root))!=shell:
  raise ValueError('tracked Shell output bindings differ from authenticated Source')
 helpers=load('kykeon_dispatch_helpers_render',root/'soma/render-shell-dispatch-helpers.py')
 if helpers.rendered(shell,helpers.audited_fragment(root))!=shell:
  raise ValueError('tracked Shell dispatch helpers differ from authenticated Source')
 arithmetic=load('kykeon_arithmetic_root_render',root/'soma/render-shell-arithmetic.py')
 if arithmetic.rendered(shell,arithmetic.audited_fragment(root))!=shell:
  raise ValueError('tracked Shell arithmetic assembly differs from authenticated Source')
 path_root=load('kykeon_path_root_render',root/'soma/render-shell-path.py')
 if path_root.rendered(shell,path_root.audited_fragment(root))!=shell:
  raise ValueError('tracked Shell path assembly differs from authenticated Source')
 filesystem=load('kykeon_filesystem_root_render',root/'soma/render-shell-filesystem.py')
 if filesystem.rendered(shell,filesystem.audited_fragment(root))!=shell:
  raise ValueError('tracked Shell filesystem assembly differs from authenticated Source')
 catalog=load('kykeon_catalog_render',root/'soma/render-shell-catalog.py')
 if catalog.rendered(shell,catalog.audited_declarations(root))!=shell:
  raise ValueError('tracked Shell catalogs differ from authenticated Source')
 command=load('kykeon_command_render',root/'soma/render-shell-command.py')
 if command.rendered(shell,command.audited_fragment(root))!=shell:
  raise ValueError('tracked Shell dispatcher differs from authenticated Source')
 parsed=load('kykeon_parsed_render',root/'soma/render-shell-parsed.py')
 if parsed.rendered(shell,parsed.audited_fragment(root))!=shell:
  raise ValueError('tracked Shell interpreter differs from authenticated Source')
 pairs={
  catalog.BEGIN.format(name=name):catalog.END.format(name=name)for name in catalog.NAMES
 }
 pairs[storage_types.PARTS['shell'][2]]=storage_types.PARTS['shell'][3]
 pairs[entry.BEGIN]=entry.END
 pairs[helpers.BEGIN]=helpers.END
 pairs.update(output_bindings.PAIRS)
 pairs[header.BEGIN]=header.END
 pairs.update(predicates.PAIRS)
 pairs[arithmetic.BEGIN]=arithmetic.END
 pairs[path_root.BEGIN]=path_root.END
 pairs[filesystem.BEGIN]=filesystem.END
 pairs[command.BEGIN]=command.END
 pairs[parsed.BEGIN]=parsed.END
 state=load('kykeon_shell_state_render',root/'soma/render-shell-state.py')
 if state.rendered(shell,state.audited_fragment(root))!=shell:
  raise ValueError('tracked Shell channel/state assembly differs from authenticated Source')
 pairs[state.BEGIN]=state.END
 scope=load('kykeon_shell_scope_render',root/'soma/render-shell-scope.py')
 if scope.rendered(shell,scope.audited_fragment(root))!=shell:
  raise ValueError('tracked Shell scope assembly differs from authenticated Source')
 pairs[scope.BEGIN]=scope.END
 command_runtime=load('kykeon_shell_command_runtime_render',root/'soma/render-shell-command-runtime.py')
 if command_runtime.rendered(shell,command_runtime.audited_fragment(root))!=shell:
  raise ValueError('tracked Shell command runtime assembly differs from authenticated Source')
 pairs[command_runtime.BEGIN]=command_runtime.END
 scanner=load('kykeon_shell_scanner_render',root/'soma/render-shell-scanner.py')
 if scanner.rendered(shell,scanner.audited_fragment(root))!=shell:
  raise ValueError('tracked Shell scanner assembly differs from authenticated Source')
 pairs[scanner.BEGIN]=scanner.END
 kernel=(root/'unikernel/lx/kernel.ml').read_text()
 if storage_types.rendered('image',kernel,storage_fragments['image'])!=kernel:
  raise ValueError('tracked public image type equation differs from authenticated Source')
 logger=load('kykeon_kernel_logger_render',root/'soma/render-kernel-logger.py')
 if logger.rendered(kernel,logger.audited_fragment(root))!=kernel:
  raise ValueError('tracked Kernel logger differs from authenticated Source')
 public_bindings=load('kykeon_kernel_public_render',root/'soma/render-kernel-public-bindings.py')
 if public_bindings.rendered(kernel,public_bindings.audited_fragments(root))!=kernel:
  raise ValueError('tracked public Kernel bindings differ from authenticated Source')
 modules=load('kykeon_kernel_module_aliases_render',root/'soma/render-kernel-module-aliases.py')
 if modules.rendered(kernel,modules.audited_fragments(root))!=kernel:
  raise ValueError('tracked Kernel namespaces differ from authenticated Source')
 descriptors=load('kykeon_kernel_descriptor_readiness_render',root/'soma/render-kernel-descriptor-readiness.py')
 if descriptors.rendered(kernel,descriptors.audited_fragment(root))!=kernel:
  raise ValueError('tracked Kernel descriptor/readiness assembly differs from authenticated Source')
 bootstrap=load('kykeon_kernel_execution_bootstrap_render',root/'soma/render-kernel-execution-bootstrap.py')
 if bootstrap.rendered(kernel,bootstrap.audited_fragments(root))!=kernel:
  raise ValueError('tracked Kernel execution/bootstrap phases differ from authenticated Source')
 early=load('kykeon_kernel_early_render',root/'soma/render-kernel-early.py')
 if early.rendered(kernel,early.audited_fragment(root))!=kernel:
  raise ValueError('tracked Kernel early assembly differs from authenticated Source')
 kernel_filesystem=load('kykeon_kernel_filesystem_render',root/'soma/render-kernel-filesystem.py')
 if kernel_filesystem.rendered(kernel,kernel_filesystem.audited_fragment(root))!=kernel:
  raise ValueError('tracked Kernel filesystem assembly differs from authenticated Source')
 routing=load('kykeon_kernel_routing_render',root/'soma/render-kernel-routing.py')
 if routing.rendered(kernel,routing.audited_fragment(root))!=kernel:
  raise ValueError('tracked Kernel routing differs from authenticated Source')
 runtime=load('kykeon_kernel_runtime_render',root/'soma/render-kernel-runtime.py')
 if runtime.rendered(kernel,runtime.audited_fragment(root))!=kernel:
  raise ValueError('tracked Kernel runtime differs from authenticated Source')
 program=load('kykeon_kernel_program_render',root/'soma/render-kernel-program.py')
 if program.rendered(kernel,program.audited_fragment(root))!=kernel:
  raise ValueError('tracked Kernel program assembly differs from authenticated Source')
 exec_clone=load('kykeon_kernel_exec_clone_render',root/'soma/render-kernel-exec-clone.py')
 if exec_clone.rendered(kernel,exec_clone.audited_fragment(root))!=kernel:
  raise ValueError('tracked Kernel exec/clone assembly differs from authenticated Source')
 io=load('kykeon_kernel_io_render',root/'soma/render-kernel-io.py')
 if io.rendered(kernel,io.audited_fragment(root))!=kernel:
  raise ValueError('tracked Kernel object I/O assembly differs from authenticated Source')
 image_mapping=load('kykeon_kernel_image_mapping_render',root/'soma/render-kernel-image-mapping.py')
 if image_mapping.rendered(kernel,image_mapping.audited_fragment(root))!=kernel:
  raise ValueError('tracked Kernel image/mapping assembly differs from authenticated Source')
 syscall_effects=load('kykeon_kernel_syscall_effects_render',root/'soma/render-kernel-syscall-effects.py')
 if syscall_effects.rendered(kernel,syscall_effects.audited_fragment(root))!=kernel:
  raise ValueError('tracked Kernel syscall effects assembly differs from authenticated Source')
 lifecycle=load('kykeon_kernel_lifecycle_render',root/'soma/render-kernel-lifecycle.py')
 if lifecycle.rendered(kernel,lifecycle.audited_fragment(root))!=kernel:
  raise ValueError('tracked Kernel lifecycle/creation assembly differs from authenticated Source')
 regions={Path('unikernel/lx/shell.ml'):pairs,
          Path('unikernel/lx/kernel.ml'):{logger.BEGIN:logger.END,**public_bindings.PAIRS,routing.BEGIN:routing.END,runtime.BEGIN:runtime.END,program.BEGIN:program.END,exec_clone.BEGIN:exec_clone.END,io.BEGIN:io.END,image_mapping.BEGIN:image_mapping.END,lifecycle.BEGIN:lifecycle.END,syscall_effects.BEGIN:syscall_effects.END,descriptors.BEGIN:descriptors.END,kernel_filesystem.BEGIN:kernel_filesystem.END,early.BEGIN:early.END,**bootstrap.PAIRS,**modules.PAIRS,storage_types.PARTS['image'][2]:storage_types.PARTS['image'][3]}}
 tracked=subprocess.check_output(['git','ls-files','-z','--','unikernel'],cwd=root).decode().strip('\0').split('\0')
 files=[Path(name)for name in tracked if Path(name).suffix in {'.ml','.mli'}and 'test'not in Path(name).parts]
 handwritten=0
 for path in files:
  # A tracked whole compiler product has already passed complete Source and
  # product byte authentication above. Region parsing is for mixed files only.
  if path.parent==Path('unikernel/lx') and path.name in whole_products:
   continue
  end=None
  for line in(root/path).read_text().splitlines():
   if line in regions.get(path,{}):
    if end is not None:raise ValueError('nested generated regions')
    end=regions[path][line];continue
   if end is not None:
    if line==end:end=None
    continue
   if line.strip():handwritten+=1
  if end is not None:raise ValueError('unterminated generated region')
 if details is not None:
  details.update(regions=regions,files=files,receipts=len(generator.MODULES),source_hashes=sources,product_hashes=products,contracts=contracts)
 adapters=sum(path.name.endswith('_adapter.ml')for path in files)
 print(f'{len(generator.MODULES)} receipts, {sources} source hashes, {products} products, {contracts} local contracts')
 print(f'{handwritten} unowned nonblank production OCaml lines in {len(files)} tracked files; {adapters} tracked adapters. Receipt coverage does not establish Soma-only generation.')
 return handwritten

if __name__=='__main__':audit()
