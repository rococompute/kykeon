#!/usr/bin/env python3
"""Expose byte-exact private callback bodies, preserving each nominal backend."""
from pathlib import Path
import sys
source=Path(sys.argv[1]).read_text()
start=source.index('  and expand_marked ')
command=source.index('~command:(fun payload ->',start)
arithmetic=source.index('~arithmetic:(fun payload ->',command)
end=source.index('\n  and expand ?(',arithmetic)
def body(begin,end,header):
 text=source[begin+len(header):end].rstrip()
 if not text.endswith(')'):raise SystemExit('callback extraction boundary changed')
 return text[:-1]
output='open Lwt.Infix\ninclude '+sys.argv[3]+'\n'
output+='let command_callback io out payload =\n'+body(command,arithmetic,'~command:(fun payload ->')+'\n'
output+='let arithmetic_callback expand io out payload =\n'+body(arithmetic,end,'~arithmetic:(fun payload ->')+'\n'
Path(sys.argv[2]).write_text(output)
