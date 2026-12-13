"""Generate startup constants from the explicit retained tuning profile."""
from pathlib import Path
import json
root=Path(__file__).resolve().parents[1]
p=json.loads((root/'boot_profile.json').read_text(encoding='utf-8'))
r=p['registers']
assert r['1A']==0x8000|round(p['kp']*256)
assert r['1B']==0x8000|round(p['ki_per_sample']*32768)
assert r['11']==2 and p['sample_rate_hz']==50_000_000/(2*(r['11']+1))
assert p['optimization_id']=='F630'
assert r['1E']<=r['19']<=r['1F'] and 0<=r['18']<=16383
assert 2 <= p['filter_shift'] <= 6 and 0 <= p['d_gain'] < 8
assert r['50'] == ((p['filter_shift'] << 8) | round(p['d_gain'] * 32))
cal = p['ch1_calibration']
lo, hi = cal['zero_code'], cal['full_code']
if type(lo) is not int or type(hi) is not int or not (-131072 <= lo < hi <= 131071):
    raise ValueError("Expected two ordered signed 18-bit calibration codes")
shunt = cal['pulldown_ohm']
if shunt != 20000 or not 0 <= r['21'] < 16384:
    raise ValueError("Unexpected shunt or light threshold")
span = hi - lo
# Two independently rounded gains avoid an extra rounding of the UART target.
g10 = ((400000 << 22) + span//2)//span
g1 = ((40000 << 25) + span//2)//span
if not (0 < g10 < 2**24 and 0 < g1 < 2**24):
    raise ValueError("Calibration span too short for the FPGA multiplier")
text='// Generated from boot_profile.json. The analog target is read-only.\n'
text+=f"`define BOOT_ADC_HALF 16'd{r['11']}\n"
for macro,addr in [('SETPOINT','18'),('BIAS','19'),('KP','1A'),('KI','1B')]:
    text+=f"`define BOOT_{macro} 16'd{r[addr]}\n"
for key, value in [('SHUNT_OHM',shunt),('LIGHT_TH',r['21']),('ZERO',lo),('FULL',hi),('GAIN10_Q22',g10),('GAIN1_Q25',g1)]:
    text += f"`define CH1_{key} {value}\n"
g=p['analog_gate']
wake, sleep = g['wake_mv'], g['sleep_mv']
if not (0 <= sleep < wake <= 10000):
    raise ValueError('Check analog wake and sleep levels')
ch2=p['second_loop']
text += f"`define BOOT_D_CFG 11'd{r['50']}\n"
for key,scale,gain in [('KP',256,ch2['kp']),('KI',32768,ch2['ki_per_sample'])]:
    raw=round(gain*scale)
    assert 0 <= raw < 32768
    text += f"`define CH2_BOOT_{key} 16'd{32768+raw}\n"
lo2,hi2=ch2['zero_code'],ch2['full_code']
if ch2['pulldown_ohm'] != 20000 or not (0 <= lo2 < hi2 <= 131071 and hi2-lo2 >= 100000):
    raise ValueError('Check CH2 20k reference voltage calibration')
gain2=((1 << 34)+(hi2-lo2)//2)//(hi2-lo2)
wake2,sleep2=ch2['wake_mv'],ch2['sleep_mv']
if not 0 <= sleep2 < wake2 <= 10000:
    raise ValueError("Check CH2 analog gate thresholds")
dark,full,uw=ch2['dark_code'],ch2['nominal_full_code'],ch2['full_uw']
if not (0 <= dark < full < 16383 and dark <= 16370 and 0 <= uw <= 40000):
    raise ValueError('Check CH2 PD span and calibration')
if ch2['standby_code'] != 545 or ch2['boot'] != 'auto_analog':
    raise ValueError('F630 expects automatic analog standby with code 545')
for key,value in [('WAKE_CODES',(wake*131072+12499)//12500),('SLEEP_CODES',sleep*131072//12500),
                  ('CH2_WAKE',(wake2*131072+12499)//12500),('CH2_SLEEP',sleep2*131072//12500),
                  ('CH2_ZERO',lo2),('CH2_REF_FULL',hi2),('CH2_GAIN_Q34',gain2),
                  ('CH2_DARK',dark),('CH2_FULL',full),('CH2_UW',uw)]:
    text+=f"`define {key} {value}\n"
(root/'rtl/boot_profile.vh').write_text(text,encoding='ascii')
print('PROFILE_PASS',p['name'],f"Kp={p['kp']} Ki={p['ki_per_sample']}")
