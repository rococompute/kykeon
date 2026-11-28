"""Test-only boundary adapter for the unchanged frozen observation harnesses.

Production units contain no region comments. Authenticate native project spans,
then expose legacy selection labels only in memory to existing test projections.
No production source, frozen oracle or behavioral assertion is rewritten.
"""
from hashlib import sha256
import json
from pathlib import Path
import tomllib


def read_source(path, *args, **kwargs):
    path = Path(path)
    text = path.read_text(*args, **kwargs)
    if path.name not in {'kernel.ml', 'shell.ml'}:
        return text
    if '(* BEGIN SOMA GENERATED ' in text or '(* END SOMA GENERATED ' in text:
        raise ValueError('production test input unexpectedly contains legacy markers')
    data = path.read_bytes()
    receipt = tomllib.loads(Path(str(path) + '.soma-parts.toml').read_text())
    if receipt['format'] != 1 or receipt['output'] != path.name or sha256(data).hexdigest() != receipt['sha256']:
        raise ValueError('test projection: stale native whole-unit source map')
    positions, cursor = {}, 0
    for part in receipt['parts']:
        if 'whitespace' in part:
            value = part['whitespace'].encode()
            if value.strip(b' \t\r\n') or data[cursor:cursor + len(value)] != value:
                raise ValueError('test projection: invalid native whitespace span')
            cursor += len(value)
        else:
            size = part['size']
            if type(size) is not int or size < 0 or cursor + size > len(data):
                raise ValueError('test projection: invalid whole-artifact span')
            if sha256(data[cursor:cursor + size]).hexdigest() != part['sha256'] or part['artifact'] in positions:
                raise ValueError('test projection: changed or duplicate whole artifact')
            positions[part['artifact']] = cursor, cursor + size
            cursor += size
    if cursor != len(data):
        raise ValueError('test projection: unaccounted source bytes')
    definitions = json.loads(Path(__file__).with_name('markerless-regions.json').read_text())[path.name]
    insertions, end = [], 0
    for region in definitions:
        start = positions[region['first']][0] - region['leading']
        stop = positions[region['last']][1] + region['trailing']
        if not (end <= start < stop <= len(data)):
            raise ValueError('test projection: overlapping native selection spans')
        if data[start:positions[region['first']][0]].strip() or data[positions[region['last']][1]:stop].strip():
            raise ValueError('test projection: selection boundary contains non-whitespace')
        insertions.extend([(start, (region['begin'] + '\n').encode()), (stop, (region['end'] + '\n').encode())])
        end = stop
    for offset, marker in reversed(insertions):
        data = data[:offset] + marker + data[offset:]
    return data.decode(kwargs.get('encoding') or 'utf-8')
