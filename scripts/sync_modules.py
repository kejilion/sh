#!/usr/bin/env python3
"""Sync and verify SHA-256 module manifests and deterministic lib/modules.tar.gz across kejilion.sh, cn/kejilion.sh, and lib/*.sh."""
import argparse
import gzip
import hashlib
import io
import subprocess
import tarfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LIB_DIR = ROOT / 'lib'
BUNDLE_PATH = LIB_DIR / 'modules.tar.gz'
BEGIN = '# BEGIN GENERATED MODULE MANIFEST\n'
END = '# END GENERATED MODULE MANIFEST\n'


def build_bundle(modules):
    tar_buf = io.BytesIO()
    with tarfile.open(fileobj=tar_buf, mode='w', format=tarfile.USTAR_FORMAT) as tf:
        for mod in modules:
            data = (LIB_DIR / f'{mod}.sh').read_bytes()
            ti = tarfile.TarInfo(name=f'{mod}.sh')
            ti.size = len(data)
            ti.mode = 0o644
            ti.uid = 0
            ti.gid = 0
            ti.uname = 'root'
            ti.gname = 'root'
            ti.mtime = 0
            tf.addfile(ti, io.BytesIO(data))
    gz_buf = io.BytesIO()
    with gzip.GzipFile(filename='', mode='wb', fileobj=gz_buf, compresslevel=9, mtime=0) as gz:
        gz.write(tar_buf.getvalue())
    return gz_buf.getvalue()


def compute_manifest():
    modules = sorted(p.stem for p in LIB_DIR.glob('*.sh'))
    if not modules:
        raise SystemExit('No modules found in lib/*.sh')
    hashes = {}
    for mod in modules:
        data = (LIB_DIR / f'{mod}.sh').read_bytes()
        hashes[mod] = hashlib.sha256(data).hexdigest()
    bundle_bytes = build_bundle(modules)
    bundle_sha = hashlib.sha256(bundle_bytes).hexdigest()
    lines = [BEGIN, f"KJ_MOD_BUNDLE_SHA256='{bundle_sha}'\n", 'kj_mod_sha256() {\n', '\tcase "$1" in\n']
    for mod in modules:
        lines.append(f"\t\t{mod}) KJ_MOD_HASH='{hashes[mod]}' ;;\n")
    lines.append("\t\t*) KJ_MOD_HASH=''; return 1 ;;\n")
    lines.append('\tesac\n')
    lines.append('}\n')
    lines.append('kj_mod_list() {\n')
    lines.append("\tprintf '%s\\n' " + ' '.join(modules) + '\n')
    lines.append('}\n')
    lines.append(END)
    return ''.join(lines), modules, bundle_bytes, bundle_sha


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()

    manifest, modules, bundle_bytes, bundle_sha = compute_manifest()
    root_sh = ROOT / 'kejilion.sh'
    cn_sh = ROOT / 'cn' / 'kejilion.sh'

    if args.check:
        if not BUNDLE_PATH.is_file() or BUNDLE_PATH.read_bytes() != bundle_bytes:
            raise SystemExit(f'Module bundle {BUNDLE_PATH} is missing or out of date (expected sha256 {bundle_sha})')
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
        print(f'OK: {len(modules)} modules + modules.tar.gz ({len(bundle_bytes)} B) verified, manifests and cn/kejilion.sh in sync.')
    else:
        if not BUNDLE_PATH.is_file() or BUNDLE_PATH.read_bytes() != bundle_bytes:
            BUNDLE_PATH.write_bytes(bundle_bytes)
        text = root_sh.read_text(encoding='utf-8')
        if text.count(BEGIN) != 1 or text.count(END) != 1:
            raise SystemExit(f'Missing manifest markers in {root_sh}')
        s, e = text.index(BEGIN), text.index(END) + len(END)
        updated = text[:s] + manifest + text[e:]
        root_sh.write_text(updated, encoding='utf-8', newline='\n')
        cn_updated = updated.replace('canshu="default"\n', 'canshu="CN"\n', 1)
        cn_sh.write_text(cn_updated, encoding='utf-8', newline='\n')
        print(f'Updated manifests + modules.tar.gz ({len(bundle_bytes)} B, sha256={bundle_sha[:12]}...) for {len(modules)} modules.')


if __name__ == '__main__':
    main()
