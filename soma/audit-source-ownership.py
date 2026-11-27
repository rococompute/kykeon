#!/usr/bin/env python3
"""Audit Source/proofs and whole-compiler-artifact origins of production bytes."""
from __future__ import annotations
import argparse,hashlib,importlib.util,json,os,shlex,subprocess
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
def load(name,path):
 spec=importlib.util.spec_from_file_location(name,path);module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module);return module
def audit(root=ROOT):
 production=load('production_audit',root/'soma/audit-production.py');details={}
 if production.audit(root,details=details)!=0:raise ValueError('unowned production OCaml remains')
 generator=load('source_generation',root/'soma/generate-allocator.py');products={};owners={};sources=set();receipts={}
 for module in generator.MODULES:
  data=json.loads((root/'build'/('soma-'+module+'.json')).read_text());sources.update(data['source']);receipts[module]=data
  for name,digest in data['products'].items():
   if name in products and products[name]!=digest:raise ValueError('shared product disagreement: '+name)
   products[name]=digest;owners.setdefault(name,[]).append(module)
 outer={name+'.ml':name+'.rendered'for name in ['boot_outer_setup','boot_outer_execution','boot_outer_services','boot_outer_arguments','boot_outer_logging','boot_outer_net']}
 outer['unikernel.ml']='boot_outer_coordinator.rendered'
 inventory=[];platform_outputs=[]
 # `mirage configure -t hvt` (unikernel/Makefile's dune.build rule)
 # writes external platform glue here. Like _build, this is an ignored
 # generator output directory, not Kykeon's checked Source tree. Record it
 # separately rather than claiming its files are Soma compiler products.
 for path in sorted((root/'unikernel/mirage').rglob('*')):
  if path.is_file()and path.suffix in {'.ml','.mli'}:
   platform_outputs.append({'file':str(path.relative_to(root)),'sha256':hashlib.sha256(path.read_bytes()).hexdigest()})
 for directory,children,files in os.walk(root/'unikernel'):
  children[:]=[name for name in children if name not in {'test','duniverse','_build','dist','.git'}]
  if Path(directory)==root/'unikernel':children[:]=[name for name in children if name!='mirage']
  for name in sorted(files):
   path=Path(directory)/name
   if path.suffix not in {'.ml','.mli'}:continue
   rel=path.relative_to(root);digest=hashlib.sha256(path.read_bytes()).hexdigest()
   if rel in details['regions']:
    classification='authenticated mixed-origin assembly';owned=['embedded authenticated generated fragments']
   elif path.parent==root/'unikernel/lx' and name in products:
    if products[name]!=digest:raise ValueError('production product differs: '+str(rel))
    classification='authenticated generated product';owned=owners[name]
   elif path.parent==root/'unikernel'and name in outer:
    artifact=outer[name]
    if artifact not in products or products[artifact]!=digest:raise ValueError('outer boot copy differs: '+str(rel))
    assembly=artifact.removesuffix('.rendered')+'.assembly'
    classification=('compiler-owned boot assembly copy'if products.get(assembly)==digest
      else 'authenticated Python boot assembly copy');owned=owners[artifact]
   elif rel==Path('unikernel/config.ml'):
    expected=subprocess.check_output([generator.compiler(),'mirage-config','.'],cwd=root/'unikernel')
    if path.read_bytes()!=expected:raise ValueError('Mirage configuration differs from compiler render')
    classification='compiler-generated Mirage configuration';owned=['unikernel/soma.toml']
   else:raise ValueError('unowned production OCaml: '+str(rel))
   inventory.append({'file':str(rel),'sha256':digest,'kind':classification,'owners':owned})
 if not inventory:raise ValueError('empty production inventory')
 # Each embedded region must be a whole authenticated product, independently
 # of the renderer's implementation. Retain only the delimiters already in
 # the tracked unit; no constructed declaration/snippet is accepted here.
 embedded=[]
 artifact_bytes={}
 for name,sha in products.items():
  if sha not in artifact_bytes:artifact_bytes[sha]=(name,(root/'unikernel/lx'/name).read_bytes())
 artifact_bytes=dict(artifact_bytes.values())
 for relative,pairs in details['regions'].items():
  text=(root/relative).read_bytes()
  for begin,end in pairs.items():
   start_marker,end_marker=begin.encode(),end.encode()
   if text.count(start_marker)!=1 or text.count(end_marker)!=1:raise ValueError('ambiguous embedded product region')
   first=text.index(start_marker)+len(start_marker);last=text.index(end_marker)
   if first>=last or text[first:first+1]!=b'\n':raise ValueError('invalid embedded product boundary')
   body=text[first+1:last];sha=hashlib.sha256(body).hexdigest()
   try:candidates=generator.artifact_origin.whole_composition(body,artifact_bytes)
   except ValueError as error:raise ValueError('embedded region lacks whole compiler products: '+begin)from error
   embedded.append({'file':str(relative),'begin':begin,'sha256':sha,'products':candidates})
 # Also reject tracked first-party OCaml introduced outside the production
 # tree. The two explicit test roots contain frozen oracles and host fixtures.
 tracked=subprocess.check_output(['git','ls-files','-z','--','*.ml','*.mli'],cwd=root).decode().split('\0')
 inventoried={item['file']for item in inventory};test_files=[]
 for name in filter(None,tracked):
  if name.startswith(('unikernel/lx/test/','soma/tests/')):test_files.append(name)
  elif name not in inventoried:raise ValueError('unowned tracked OCaml outside production inventory: '+name)
 docs=json.loads((root/'docs/ROOT-DOCUMENTATION-OWNERSHIP.json').read_text())
 for item in docs['blocks']:
  text=item['text'];owner=Path(item['owner'])
  if hashlib.sha256(text.encode()).hexdigest()!=item['sha256']:raise ValueError('documentation data differs')
  if owner.parent!=Path('soma')or owner.name not in sources:raise ValueError('documentation owner is not a checked Source input')
  if text not in(root/owner).read_text():raise ValueError('documentation absent from Source owner')
  if text in(root/item['original_file']).read_text():raise ValueError('handwritten root documentation remains')
 for name in docs['removed_unused_opens']:
  if 'open Lwt.Infix'in(root/name).read_text():raise ValueError('unused legacy open remains')
 # This disallows new logical assumptions rather than confusing unsafe-path
 # policy names or faithful bytes/string alias operations with proof escapes.
 import re
 proof_files=[p for p in(root/'soma').iterdir()if p.suffix in {'.soma','.definition','.exp'}]
 for path in proof_files:
  if re.search(r'(?m)^\s*(?:Axiom|Axioms|Admitted|admit)\b',path.read_text()):raise ValueError('unproved Source declaration: '+path.name)
 missing_origins=sorted(name for name,receipt in receipts.items()if 'product_origins'not in receipt or 'compiler_artifacts'not in receipt)
 origin_report=None if missing_origins else generator.artifact_origin.audit(root,generator.MODULES)
 legacy_banners=[item['file']for item in inventory if re.search(rb'\(\* Generated from soma/[A-Za-z0-9_]+\.soma and its checked \.exp; do not edit\. \*\)',(root/item['file']).read_bytes())]
 soma_only=origin_report is not None and not legacy_banners
 if soma_only:
  for item in inventory:
   if item['kind']=='authenticated mixed-origin assembly':item['kind']='whole compiler-artifact composition with retained delimiters'
   elif item['kind']=='authenticated generated product':item['kind']='whole compiler-artifact product'
   elif item['kind']=='authenticated Python boot assembly copy':item['kind']='whole compiler-artifact boot composition copy'
 report={key:details[key]for key in ['receipts','source_hashes','product_hashes','contracts']}
 assemblies=sorted(name for name in products if name.endswith('.assembly'))
 local=[];static=[];public=[]
 for name in assemblies:
  kinds=set()
  for owner in owners[name]:
   abi=root/'unikernel/lx'/(generator.MODULES[owner][0]+'_native_abi.manifest')
   for _,_,_,identity in map(shlex.split,abi.read_text().splitlines()[1:]):
    if identity.startswith('native-local-assembly-v1\\n'):kinds.add('local')
    if identity.startswith('native-static-assembly-v1\\n'):kinds.add('static')
    if identity.startswith('native-public-assembly-v1\\n'):kinds.add('public')
  if len(kinds)!=1:raise ValueError('assembly kind is absent or ambiguous: '+name)
  (local if kinds=={'local'}else static if kinds=={'static'}else public).append(name)
 report.update(unowned_production_lines=0,soma_only_generation_complete=soma_only,missing_origin_receipts=missing_origins,legacy_python_banners=legacy_banners,whole_artifact_origins=origin_report,embedded_whole_products=embedded,compiler_owned_assemblies=assemblies,compiler_owned_local_assemblies=local,compiler_owned_static_assemblies=static,compiler_owned_public_assemblies=public,production_ml_mli_files=len(inventory),unique_authenticated_products=len(products),checked_source_files=len(sources),documentation_blocks=len(docs['blocks']),excluded_tracked_test_files=len(test_files),external_mirage_build_outputs=platform_outputs,inventory=sorted(inventory,key=lambda v:v['file']))
 status='Soma-only whole-artifact origin checks passed.'if soma_only else f'Soma-only generation remains incomplete: {len(missing_origins)} receipts lack origin coverage; {len(legacy_banners)} files retain Python banners.'
 print(f"Byte provenance: {len(inventory)} production ML/Mli files, {len(products)} unique authenticated products; {len(local)} local, {len(static)} static and {len(public)} public compiler-owned assemblies. {status}")
 return report
def main():
 parser=argparse.ArgumentParser(description=__doc__);parser.add_argument('--json',type=Path);parser.add_argument('--require-soma-only',action='store_true');args=parser.parse_args();report=audit()
 if args.json:args.json.write_text(json.dumps(report,indent=2)+'\n')
 if args.require_soma_only and not report['soma_only_generation_complete']:raise SystemExit('Soma-only whole-artifact origin coverage is incomplete')
if __name__=='__main__':main()
