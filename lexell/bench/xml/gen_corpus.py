#!/usr/bin/env python3
"""Deterministic XML benchmark corpus generator (medium SVG-like and large catalog)."""
import sys


def gen_catalog(path, records=10000):
    with open(path, 'w', encoding='utf-8') as f:
        f.write('<?xml version="1.0" encoding="UTF-8"?>\n')
        f.write('<catalog xmlns="urn:example:catalog" xmlns:m="urn:example:meta">\n')
        for i in range(records):
            cat = ('books', 'audio', 'tools', 'games')[i % 4]
            lang = ('en', 'de', 'fr', 'ja')[i % 4]
            price = f'{10 + (i % 90)}.{(i * 7) % 100:02d}'
            f.write(
                f'  <item id="it-{i}" category="{cat}" xml:lang="{lang}">\n'
                f'    <title>Item &amp; Record #{i}</title>\n'
                f'    <m:meta sku="SKU-{i:06d}" active="true"/>\n'
                f'    <price currency="USD">{price}</price>\n'
                f'    <tags><tag>alpha</tag><tag>beta</tag><tag>v{i % 10}</tag></tags>\n'
                f'  </item>\n'
            )
        f.write('</catalog>\n')


if __name__ == '__main__':
    out = sys.argv[1]
    n = int(sys.argv[2]) if len(sys.argv) > 2 else 10000
    gen_catalog(out, n)
