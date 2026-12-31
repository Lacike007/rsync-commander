#!/usr/bin/env python3
"""Záloha na disk, ktorý niekto vytiahne uprostred kopírovania (len macOS): skutočné dočasné obrazy diskov, žiadne iné disky.

    python3 scripts/testing/disk_fault_test.py APFS|ExFAT|MS-DOS|FULL [jadro]

Overí: chybu namiesto úspechu, žiadny neúplný súbor pod pravým menom, dokončenie po pripojení (súčty SHA-256), upratané
zvyšky, žiadne verzie bez zmeny súboru, počet ponechaných verzií; FULL = plný disk. Každá časť trvá do 10 sekúnd."""
import hashlib, os, random, shutil, signal, subprocess, sys, tempfile, time, unicodedata
# Po prekročení časového limitu (run_limited.py) príde TERM: skončiť cez finally, aby sa obraz disku odpojil.
signal.signal(signal.SIGTERM, lambda *_: sys.exit(124))
W=tempfile.mkdtemp(prefix='rsc-disk-fault-'); ENG=os.path.abspath(sys.argv[2] if len(sys.argv)>2 else '.build/release/RsyncCommander')
random.seed(1)
PART=sys.argv[1] if len(sys.argv)>1 else 'APFS'; SRC=W+'/src-'+PART
for x in ('Dokumenty/Čísla','Fotky'): os.makedirs(SRC+'/'+x,exist_ok=True)
for i in range(60):
    p=f"{SRC}/{'Dokumenty/Čísla' if i%2 else 'Fotky'}/súbor {i:02d}.bin"
    open(p,'wb').write(random.randbytes(2_000_000))
os.path.lexists(SRC+'/Fotky/odkaz') or os.symlink('súbor 00.bin',SRC+'/Fotky/odkaz')
def sh(*a,timeout=120,**k): return subprocess.run(a,capture_output=True,text=True,timeout=timeout,**k)
def detach(m):   # zaseknuté odpojenie nesmie zhodiť zvyšok upratovania
    try: sh('hdiutil','detach','-force',m,timeout=60)
    except subprocess.TimeoutExpired:
        global bad; bad+=1; print('FAIL odpojenie neskončilo:',m)
def sums(root):
    r={}
    for d,ds,fs in os.walk(root):
        ds[:]=[x for x in ds if x not in ('_verzie','.rsync-commander-tmp')]
        for f in fs:
            if os.path.islink(os.path.join(d,f)): continue
            if f!='.DS_Store' and not f.startswith('._'): r[unicodedata.normalize('NFC',os.path.relpath(os.path.join(d,f),root))]=hashlib.sha256(open(os.path.join(d,f),'rb').read()).hexdigest()
    return r
def run(dst,*x,popen=False):
    a=[ENG,'--headless','copy',dst,SRC+'/Dokumenty',SRC+'/Fotky','--json','--no-verify','--own-temp-dir',*x]
    if popen: return subprocess.Popen(a,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
    r=sh(*a); return r.returncode,(r.stdout.strip().splitlines() or [''])[-1][:260]
def image(name,fs,size):
    img=f'{W}/{name}.dmg'; sh('rm','-f',img)
    c=sh('diskutil','image','create','blank','--fs',fs,'--size',size,'--volumeName',name,img)
    if c.returncode:   # starší macOS príkaz diskutil image nepozná
        c=sh('hdiutil','create','-size',size,'-fs',fs,'-volname',name,img)
    assert c.returncode==0,c.stderr
    return img
def attach(img,name):
    r=sh('hdiutil','attach','-nobrowse',img); assert r.returncode==0,r.stderr
    return '/Volumes/'+name
bad=0
def check(ok,what,extra=''):
    global bad; bad+=not ok; print('ok  ' if ok else 'FAIL',what,extra)
for fs in ([PART] if PART!='FULL' else []):
    name='RSC'+fs.upper().replace('-',''); assert not os.path.exists('/Volumes/'+name)
    img=image(name,fs,'400m'); m=attach(img,name)
    try:
        dst=m+'/Rsync Commander/pc'; os.makedirs(dst)
        p=run(dst,'--bw','20','--backup-dir','_verzie/2026-12-01_1000',popen=True); time.sleep(2.5)
        d=sh('hdiutil','detach','-force',m); t=time.time()
        try: out,_=p.communicate(timeout=60)
        except subprocess.TimeoutExpired: p.kill(); raise
        check(p.returncode!=0,f'{fs}: odpojenie počas behu = chyba, nie úspech',f'kód {p.returncode}, {time.time()-t:.1f}s: '+(out.strip().splitlines() or [''])[-1][:220])
        check(not os.path.exists(m),f'{fs}: na mieste disku nič nevzniklo')
        attach(img,name); part=sums(dst); full=sums(SRC)
        wrong=[k for k,v in part.items() if full.get(k)!=v]
        print('     po odpojení:',len(part),'súborov, z toho iných/dočasných:',wrong[:4])
        check(not [k for k in wrong if k in full],f'{fs}: pod pravým menom nie je neúplný súbor')
        print('     zvyšky v dočasnom:',os.listdir(dst+'/.rsync-commander-tmp'))
        if fs!='APFS':   # osirený „._“ bez svojho súboru (po vytiahnutí ostane len občas, preto ho test vyrobí sám)
            with open(dst+'/.rsync-commander-tmp/._osirely.bin.abc','wb') as f: f.write(b'x')
        c=run(dst,'--backup-dir','_verzie/2026-12-02_1000'); check(os.listdir(dst+'/.rsync-commander-tmp')==[],f'{fs}: dočasný priečinok je po dokončení prázdny'); got=sums(dst)
        check(c[0]==0 and all(got.get(k)==v for k,v in full.items()),f'{fs}: po pripojení sa dokončila, súčty sedia',c[1][:120])
        check(set(got)==set(full),f'{fs}: žiadne zvyšky po prerušení',str(sorted(set(got)-set(full))[:5]))
        c=run(dst,'--backup-dir','_verzie/2026-12-02_1100'); check(not os.path.exists(dst+'/_verzie/2026-12-02_1100'),f'{fs}: beh bez zmeny nevytvoril verzie')
        for n in (3,4,5):
            f=SRC+'/Fotky/súbor 02.bin'; open(f,'wb').write(random.randbytes(2_000_000)); os.utime(f,(time.time()+n*10,)*2)
            c=run(dst,'--backup-dir',f'_verzie/2026-12-0{n}_1000'); check(c[0]==0,f'{fs}: zmena {n}')
        have=[x for x in sorted(os.listdir(dst+'/_verzie')) if os.path.exists(f'{dst}/_verzie/{x}/Fotky/súbor 02.bin')]
        r=sh(ENG,'--tidy-versions',dst,'2','2026-12-05_1000'); left=[x for x in sorted(os.listdir(dst+'/_verzie')) if os.path.exists(f'{dst}/_verzie/{x}/Fotky/súbor 02.bin')]
        check(len(have)==3 and left==have[-2:],f'{fs}: z 3 verzií ostali 2 najnovšie',f'{have}->{left} {r.stdout.strip()}')
        check(sums(dst)==sums(SRC),f'{fs}: aktuálna záloha po upratovaní sedí')
    finally:
        detach(m); os.remove(img)
if PART!='FULL': shutil.rmtree(W); print('spolu chýb:',bad); sys.exit(bad>0)
name='RSCFULL'; img=image(name,'ExFAT','60m'); m=attach(img,name)
try:
    dst=m+'/Rsync Commander/pc'; os.makedirs(dst); c=run(dst,'--backup-dir','_verzie/2026-12-01_1000')
    check(c[0]!=0,'plný disk = chyba',c[1]); full=sums(SRC); got=sums(dst)
    check(not [k for k in got if k in full and got[k]!=full[k]],'plný disk: čo je pod pravým menom, je celé',f'{len(got)} súborov, zvyšky {[k for k in got if k not in full][:3]}')
finally:
    detach(m); os.remove(img)
shutil.rmtree(W); print('spolu chýb:',bad); sys.exit(bad>0)
