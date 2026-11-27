#!/usr/bin/env python3
"""Compile the complete unchanged public module under identical leaf hooks."""
import markerless_projection
from pathlib import Path
import sys
prefix='\n'.join('module '+name+'=Textutil_frontend_probe.'+replacement for name,replacement in [
 ('Cmd','Cmd'),('Vfs','Vfs'),('Textutil_core','Core'),('Textutil_options_adapter','Options'),('Textutil_options','Options_source'),
 ('Textutil_stream_command_adapter','Frozen_stream'),('Textutil_stream_command_native','Stream'),('Textutil_sort_command_adapter','Frozen_sort'),
 ('Textutil_sort_command_native','Sort'),
 ('Textutil_transform_command_adapter','Transform'),('Textutil_transform_command','Transform_source'),('Textutil_diff_command_adapter','Diff'),
 ('Textutil_diff_command','Diff_policy'),('Textutil_mktemp_adapter','Mktemp'),('Textutil_mktemp','Mktemp_source'),
 ('Textutil_checksum_adapter','Checksum'),('Textutil_checksum','Checksum_source'),('Textutil_seq_adapter','Seq'),('Textutil_seq','Seq_source'),('Textutil_date_adapter','Date'),('Textutil_date_native','Date')])+'\n'
tail=''
if len(sys.argv)>3:
 if sys.argv[3]!='--plain':raise SystemExit('unknown fixture mode')
 prefix='';tail=markerless_projection.read_source(Path(sys.argv[4]))
Path(sys.argv[2]).write_text(prefix+markerless_projection.read_source(Path(sys.argv[1]))+tail)
