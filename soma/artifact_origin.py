"""Copy-only build products with whole-artifact byte provenance.

These tags are build metadata, not runtime code or a proof of the compiler.
The trusted caller reads a completed Soma extraction directory. Publication
then permits only whole artifacts, authenticated receipt references, and ASCII
whitespace. The final audit resolves every dependency reference recursively.
"""
from __future__ import annotations
import hashlib
import json
from pathlib import Path


def digest(data):
    return hashlib.sha256(data).hexdigest()


class Product(bytes):
    def __new__(cls, data, origins):
        value = super().__new__(cls, data)
        value.origins = tuple(origins)
        return value

    @staticmethod
    def whitespace(data):
        if not isinstance(data, bytes) or data.strip(b' \t\r\n'):
            raise ValueError('Python content cannot be inserted into a compiler product')
        return Product(data, [] if not data else [{
            'kind': 'whitespace', 'size': len(data), 'sha256': digest(data)}])

    def __add__(self, other):
        if not isinstance(other, Product):
            other = self.whitespace(other)
        return Product(bytes(self) + bytes(other), self.origins + other.origins)

    def __radd__(self, other):
        return self.whitespace(other) + self


class CompilerProducts:
    def __init__(self, owner, directory):
        self.owner = owner
        self.directory = Path(directory).resolve()
        self.artifacts = {}

    def read(self, path):
        path = Path(path)
        data = path.read_bytes()
        # Source/proof inputs can be hashed through this reader, but do not
        # acquire compiler provenance and cannot be published as products.
        if path.resolve().parent != self.directory:
            return data
        description = {'size': len(data), 'sha256': digest(data)}
        previous = self.artifacts.setdefault(path.name, description)
        if previous != description:
            raise ValueError('compiler artifact changed during publication: ' + path.name)
        return Product(data, [{'kind': 'compiler', 'owner': self.owner,
                              'artifact': path.name, **description}])


def receipt_product(owner, name, data, receipt):
    if Path(name).name != name or digest(data) != receipt['products'][name]:
        raise ValueError('dependency product provenance differs: ' + name)
    return Product(data, [{'kind': 'receipt', 'owner': owner, 'product': name,
                          'size': len(data), 'sha256': digest(data)}])


def publication_origins(products):
    for name, data in products.items():
        if not isinstance(data, Product):
            raise ValueError('product is not a whole compiler artifact composition: ' + name)
    return {name: list(data.origins) for name, data in products.items()}


def whole_composition(data, products):
    """Cover existing embedded bytes by whole products and ASCII whitespace.

    Keep alternative matches: one complete product can be a prefix of another.
    No substring of a product is an admissible edge.
    """
    buckets = {}
    for name, value in products.items():
        if value:
            buckets.setdefault(value[0], []).append((name, value))
    previous = {0: None}
    pending = [0]
    while pending:
        start = pending.pop()
        if start == len(data):
            parts = []
            while start:
                prior, name = previous[start]
                if name is not None:
                    parts.append(name)
                start = prior
            if not parts:
                raise ValueError('embedded region contains no whole compiler product')
            return list(reversed(parts))
        edges = []
        if data[start] in b' \t\r\n':
            edges.append((start + 1, None))
        edges.extend((start + len(value), name) for name, value in buckets.get(data[start], [])
                     if data.startswith(value, start))
        for end, name in edges:
            if end not in previous:
                previous[end] = start, name
                pending.append(end)
    raise ValueError('embedded region is not a composition of whole compiler products')


def audit(root, modules):
    """Prove byte coverage by whole fresh compiler outputs/receipt references.

    Caller also runs the Source/proof/assumption audit. A compiler leaf is the
    exact size/hash captured from a completed extraction, not a selected span
    of that file. Receipt edges must match the entire dependency product.
    """
    root = Path(root)
    receipts = {name: json.loads((root / 'build' / ('soma-' + name + '.json')).read_text())
                for name in modules}
    complete, visiting = set(), set()
    counts = {'products': 0, 'compiler_segments': 0, 'dependency_segments': 0,
              'whitespace_segments': 0, 'bytes': 0}

    def check(owner, name):
        key = owner, name
        if key in complete:
            return
        if key in visiting:
            raise ValueError('cyclic product origin: ' + repr(key))
        if owner not in receipts or Path(name).name != name:
            raise ValueError('unknown product origin: ' + repr(key))
        visiting.add(key)
        receipt = receipts[owner]
        if set(receipt.get('product_origins', {})) != set(receipt['products']):
            raise ValueError('incomplete whole-artifact origin inventory: ' + owner)
        data = (root / 'unikernel/lx' / name).read_bytes()
        if digest(data) != receipt['products'][name]:
            raise ValueError('product bytes differ: ' + repr(key))
        cursor = 0
        for part in receipt['product_origins'][name]:
            size = part['size']
            if not isinstance(size, int) or isinstance(size, bool) or size < 0 or cursor + size > len(data):
                raise ValueError('invalid product origin size: ' + repr(key))
            segment = data[cursor:cursor + size]
            if digest(segment) != part['sha256']:
                raise ValueError('product origin bytes differ: ' + repr(key))
            kind = part['kind']
            if kind == 'compiler':
                artifact = part['artifact']
                if (part['owner'] != owner or Path(artifact).name != artifact or
                        receipt.get('compiler_artifacts', {}).get(artifact) != {'size': size, 'sha256': part['sha256']}):
                    raise ValueError('compiler origin is not a whole recorded artifact: ' + repr(key))
                counts['compiler_segments'] += 1
            elif kind == 'receipt':
                dependency, product = part['owner'], part['product']
                check(dependency, product)
                if (root / 'unikernel/lx' / product).read_bytes() != segment:
                    raise ValueError('dependency origin is not the whole product: ' + repr(key))
                counts['dependency_segments'] += 1
            elif kind == 'whitespace':
                if segment.strip(b' \t\r\n'):
                    raise ValueError('non-whitespace Python product content: ' + repr(key))
                counts['whitespace_segments'] += 1
            else:
                raise ValueError('unknown product origin kind: ' + repr(key))
            cursor += size
        if cursor != len(data):
            raise ValueError('unowned product bytes: ' + repr(key))
        visiting.remove(key)
        complete.add(key)
        counts['products'] += 1
        counts['bytes'] += len(data)

    for owner, receipt in receipts.items():
        for name in receipt['products']:
            check(owner, name)
    return counts
