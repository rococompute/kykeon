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
 # Source/proof/origin policy is shared with the marker-free publication gate.
 # The declarative recipe is the only authority for whole-unit ordering.
 catalog=load('kykeon_catalog_validation',root/'soma/test-shell-catalog-render.py')
 catalog.audited_declarations(root)
 units=load('kykeon_unit_layout',root/'soma/unit_layout.py').checked(root)
 unit_paths={Path(unit['output']) for unit in units.values()}
 tracked=subprocess.check_output(['git','ls-files','-z','--','unikernel'],cwd=root).decode().strip('\0').split('\0')
 files=[Path(name)for name in tracked if Path(name).suffix in {'.ml','.mli'}and 'test'not in Path(name).parts]
 handwritten=0
 for path in files:
  # A tracked whole compiler product has already passed complete Source and
  # product byte authentication above. Region parsing is for mixed files only.
  if path.parent==Path('unikernel/lx') and path.name in whole_products:
   continue
  if path in unit_paths:
   continue
  handwritten+=sum(bool(line.strip()) for line in (root/path).read_text().splitlines())
 if details is not None:
  details.update(units=units,files=files,receipts=len(generator.MODULES),source_hashes=sources,product_hashes=products,contracts=contracts)
 adapters=sum(path.name.endswith('_adapter.ml')for path in files)
 print(f'{len(generator.MODULES)} receipts, {sources} source hashes, {products} products, {contracts} local contracts')
 print(f'{handwritten} unowned nonblank production OCaml lines in {len(files)} tracked files; {adapters} tracked adapters. Receipt coverage does not establish Soma-only generation.')
 return handwritten

if __name__=='__main__':audit()
