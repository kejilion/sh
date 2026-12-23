#!/usr/bin/env python3
"""Sync and verify SHA-256 module manifests across kejilion.sh, cn/kejilion.sh, and lib/*.sh."""
import argparse
import hashlib
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LIB_DIR = ROOT / 'lib'
BEGIN = '# BEGIN GENERATED MODULE MANIFEST\n'
END = '# END GENERATED MODULE MANIFEST\n'


def compute_manifest():
    modules = sorted(p.stem for p in LIB_DIR.glob('*.sh'))
    if not modules:
        raise SystemExit('No modules found in lib/*.sh')
    hashes = {}
    for mod in modules:
        data = (LIB_DIR / f'{mod}.sh').read_bytes()
        hashes[mod] = hashlib.sha256(data).hexdigest()
    lines = [BEGIN, 'kj_mod_sha256() {\n', '\tcase "$1" in\n']
    for mod in modules:
        lines.append(f"\t\t{mod}) KJ_MOD_HASH='{hashes[mod]}' ;;\n")
    lines.append("\t\t*) KJ_MOD_HASH=''; return 1 ;;\n")
    lines.append('\tesac\n')
    lines.append('}\n')
    lines.append('kj_mod_list() {\n')
    lines.append("\tprintf '%s\\n' " + ' '.join(modules) + '\n')
    lines.append('}\n')
    lines.append(END)
    return ''.join(lines), modules


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()

    manifest, modules = compute_manifest()
    root_sh = ROOT / 'kejilion.sh'
    cn_sh = ROOT / 'cn' / 'kejilion.sh'

    if args.check:
        for mod in modules:
            p = LIB_DIR / f'{mod}.sh'
            r = subprocess.run(['bash', '-n', str(p)], capture_output=True, text=True)
            if r.returncode != 0:
                raise SystemExit(f'Syntax error in {p}: {r.stderr}')
        for target in (root_sh, cn_sh):
            text = target.read_text(encoding='utf-8')
            if text.count(BEGIN) != 1 or text.count(END) != 1:
                raise SystemExit(f'Missing manifest markers in {target}')
            s, e = text.index(BEGIN), text.index(END) + len(END)
            if text[s:e] != manifest:
                raise SystemExit(f'Module manifest out of date in {target}')
            r = subprocess.run(['bash', '-n', str(target)], capture_output=True, text=True)
            if r.returncode != 0:
                raise SystemExit(f'Syntax error in {target}: {r.stderr}')
        root_norm = root_sh.read_text(encoding='utf-8').replace('canshu="default"\n', 'canshu="REGION"\n', 1)
        cn_norm = cn_sh.read_text(encoding='utf-8').replace('canshu="CN"\n', 'canshu="REGION"\n', 1)
        if root_norm != cn_norm:
            raise SystemExit('cn/kejilion.sh is out of sync with kejilion.sh')
        print(f'OK: {len(modules)} modules verified, manifests and cn/kejilion.sh in sync.')
    else:
        text = root_sh.read_text(encoding='utf-8')
        if text.count(BEGIN) != 1 or text.count(END) != 1:
            raise SystemExit(f'Missing manifest markers in {root_sh}')
        s, e = text.index(BEGIN), text.index(END) + len(END)
        updated = text[:s] + manifest + text[e:]
        root_sh.write_text(updated, encoding='utf-8', newline='\n')
        cn_updated = updated.replace('canshu="default"\n', 'canshu="CN"\n', 1)
        cn_sh.write_text(cn_updated, encoding='utf-8', newline='\n')
        print(f'Updated manifests for {len(modules)} modules in kejilion.sh and cn/kejilion.sh.')


if __name__ == '__main__':
    main()
