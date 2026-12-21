#!/usr/bin/env python3
"""Compile the checked-in String Catalog for the Command Line Tools build path."""
import json, pathlib, sys
root = pathlib.Path(__file__).resolve().parents[1]
catalog = json.loads((root/'MuseLinkMac/Resources/Localizable.xcstrings').read_text())
out = pathlib.Path(sys.argv[1])
for lang in ('en', 'zh-Hans'):
    dest=out/f'{lang}.lproj'; dest.mkdir(parents=True,exist_ok=True)
    lines=[]
    for key,item in sorted(catalog['strings'].items()):
        value=item['localizations'][lang]['stringUnit']['value']
        lines.append(f'{json.dumps(key,ensure_ascii=False)} = {json.dumps(value,ensure_ascii=False)};')
    (dest/'Localizable.strings').write_text('\n'.join(lines)+'\n')
