"""Generate startup constants from the explicit retained tuning profile."""
from pathlib import Path
import json
root=Path(__file__).resolve().parents[1]
p=json.loads((root/'boot_profile.json').read_text(encoding='utf-8'))
r=p['registers']
assert r['1A']==0x8000|round(p['kp']*256)
assert r['1B']==0x8000|round(p['ki_per_sample']*32768)
assert p['sample_rate_hz']==50_000_000//(2*(r['11']+1))
assert r['1E']<=r['19']<=r['1F'] and 0<=r['18']<=16383
cal = p['ch1_calibration']
lo, hi = cal['zero_code'], cal['full_code']
if type(lo) is not int or type(hi) is not int or not (-131072 <= lo < hi <= 131071):
    raise ValueError("Expected two ordered signed 18-bit calibration codes")
span = hi - lo
# Two independently rounded gains avoid an extra rounding of the UART target.
g10 = ((400000 << 22) + span//2)//span
g1 = ((40000 << 25) + span//2)//span
if not (0 < g10 < 2**24 and 0 < g1 < 2**24):
    raise ValueError("Calibration span too short for the FPGA multiplier")
text='// Generated from boot_profile.json. The analog target is read-only.\n'
for macro,addr in [('SETPOINT','18'),('BIAS','19'),('KP','1A'),('KI','1B')]:
    text+=f"`define BOOT_{macro} 16'd{r[addr]}\n"
for key, value in [('ZERO',lo),('FULL',hi),('GAIN10_Q22',g10),('GAIN1_Q25',g1)]:
    text += f"`define CH1_{key} {value}\n"
(root/'rtl/boot_profile.vh').write_text(text,encoding='ascii')
print('PROFILE_PASS',p['name'],f"Kp={p['kp']} Ki={p['ki_per_sample']}")
