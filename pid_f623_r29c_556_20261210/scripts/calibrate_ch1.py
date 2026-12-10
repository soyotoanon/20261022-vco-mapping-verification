"""Prepare a new calibration profile from ADC snapshots, without touching a board."""
import argparse, json, math, shutil, subprocess, sys
from pathlib import Path
root = Path(__file__).resolve().parents[1]

def fit(zero, full, mid, peak):
    if not all(math.isfinite(v) and -131072 <= v <= 131071 for v in (zero,full,mid,peak)):
        raise ValueError('Enter signed 18-bit ADC codes, not voltages.')
    lo,hi=round(zero),round(full)
    if abs(lo)>1000 or not 100000 < hi-lo <= 104000:
        raise ValueError('Implausible zero or span for Zotino + 20k. Check raw codes, ADC range and wiring.')
    def mw(raw):return min(40,max(0,40*(raw-lo)/(hi-lo)))
    if mw(peak)>=1:
        raise ValueError('Open target >= 1 mW. Check the shunt and ground before calibration.')
    # A gross sanity check, not a claim about optical accuracy.
    if abs(mw(mid)-20)>0.1:
        raise ValueError('5 V check differs from 20 mW by >0.1 mW. Recheck measurements and loading.')
    return dict(zero_code=lo,full_code=hi,origin='Bench 0 V and maximum positive Zotino code; 5 V midpoint check.',mid_code=mid,open_peak_code=peak),mw(mid),mw(peak)

if __name__=='__main__':
    a=argparse.ArgumentParser(description=__doc__)
    for key in ['zero','full','mid','peak']:a.add_argument('--'+key,type=float,required=True)
    a.add_argument('--prepare',action='store_true',help='Make a new bench project in bench_calibrated (must not exist). No programming.')
    opts=a.parse_args()
    cal,mid,peak=fit(opts.zero,opts.full,opts.mid,opts.peak)
    print(json.dumps(cal,indent=2))
    print(f'5 V target: {mid:.5f} mW; sampled open peak: {peak:.5f} mW')
    if opts.prepare:
        dest=root/'bench_calibrated'
        dest.mkdir(exist_ok=False)
        for folder in ('reference','constraints','rtl','tb','scripts'):
            shutil.copytree(root/folder,dest/folder,ignore=shutil.ignore_patterns('__pycache__'))
        cfg=json.loads((root/'boot_profile.json').read_text(encoding='utf-8'))
        cfg['ch1_calibration']=cal
        (dest/'boot_profile.json').write_text(json.dumps(cfg,indent=2)+'\n',encoding='utf-8')
        subprocess.run([sys.executable,str(dest/'scripts/generate_profile.py')],check=True,cwd=dest)
        print('Prepared:',dest)
        print('Run python scripts/verify.py then python scripts/run_build.py in that copy. No bitstream has been loaded.')
