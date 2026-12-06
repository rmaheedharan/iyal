#!/usr/bin/env python3
# Deterministic linearity evidence (Linux, needs valgrind): instruction counts of one parse at 128 KiB, 512 KiB and 2 MiB.
# A linear parser gives about 4.0 for each 4x step; a quadratic one gives 16. Wall time is noisier (cache, page faults).
# Run:  python3 -I tools/instruction-count.py   (from the cmark directory, after swift build -c release)
import os, subprocess, sys, re, tempfile
shapes={'[a](':b'[a](','[':b'[','![a](':b'![a](','*a ':b'*a ','- a\\n':b'- a\n','table rows':b'|a|b|c|\n','[a](\\n':b'[a](\n','<a ':b'<a ','~~a ':b'~~a ','[^1]':b'[^1]','refdefs':b'[a]: /u\n','closers':None}
H=os.path.abspath('.build/release/cmark-harness')
TMP=tempfile.mkdtemp()
def ir(data):
    open(TMP+'/in.md','wb').write(data)
    r=subprocess.run(['valgrind','--tool=callgrind','--callgrind-out-file=/dev/null',H,'parsefile',TMP+'/in.md','--runs','1'],capture_output=True,text=True)
    return int(re.search(r'refs:\s+([\d,]+)',r.stderr).group(1).replace(',',''))
for name,u in shapes.items():
    if u is None:
        mk=lambda n:(b'*a '*(n//6+1))[:n//2]+(b'a* '*(n//6+1))[:n-n//2]
    elif name=='table rows':
        mk=lambda n:(b'|a|b|c|\n|-|-|-|\n'+u*(n//len(u)+1))[:n]
    else:
        mk=lambda n:(u*(n//len(u)+1))[:n]
    a=ir(mk(131072)); b=ir(mk(524288)); c=ir(mk(2097152))
    print(f'{name:12s} Ir 128K={a/1e6:8.0f}M 512K={b/1e6:8.0f}M 2M={c/1e6:8.0f}M  ratio 128K->512K={b/a:.2f} 512K->2M={c/b:.2f}',flush=True)
