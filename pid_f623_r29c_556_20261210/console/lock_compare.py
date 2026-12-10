"""60-second real meter record: held DAC for 30s, feedback for 30s."""
import json, math, threading, time
from pathlib import Path

def active(c):
    return c.state.get('lock_comparison', {}).get('running', False)

def write_probe(f, value):
    f.serial.write(f.frame(1, 0x30, value))
    if f.read(0x30) != value:
        raise RuntimeError('反馈保持模式读回不符')

def start(c, cal):
    with c.lock:
        if active(c):raise ValueError('60秒对比正在采集')
        f=c.fpga
        if not f or f.firmware not in ('A624','F620','F621','F622','F623'):raise ValueError('请连接A624、F620–F623 FPGA')
        if not c.meter:raise ValueError('请先连接556nm功率计，比较使用功率计实测值')
        initial=f.snapshot()
        if not initial['pi_enabled'] or f.read(0x30)!=0 or f.read(0x23)!=0 or c.ramp_job:
            raise ValueError('请先保持正常闭环且停止其他扰动或目标渐变')
        record=dict(running=True, phase='准备', started_at=time.time()*1000, rows=[], initial=initial, target_source=initial.get('target_source','digital'), firmware=f.firmware, error='', duration_s=60, source='功率计实测 / '+c.meter.identity['model']+' / 556nm', meter_identity=c.meter.identity, kp=(initial['kp_register']&32767)/256, ki=(initial['ki_register']&32767)/32768)
        c.state['lock_comparison']=record
    threading.Thread(target=run,args=(c,f,cal,record),daemon=True,name='lock-comparison').start()

def stats(rows):
    v=[r['power_mw'] for r in rows]
    if not v:return None
    mean=sum(v)/len(v);sigma=math.sqrt(sum((x-mean)**2 for x in v)/len(v))
    return dict(count=len(v),mean_mw=mean,rms_mw=sigma,rms_percent=100*sigma/mean,peak_to_peak_mw=max(v)-min(v),sample_span_s=rows[-1]['elapsed_s']-rows[0]['elapsed_s'])

def run(c,f,cal,r):
    try:
        with c.lock:
            write_probe(f,2)
            r['held_dac_code']=f.read(0x3c)
            start_t=time.monotonic();r['phase']='未锁：保持DAC，暂停反馈'
        switched=False
        while True:
            elapsed=time.monotonic()-start_t
            if elapsed>=60:break
            with c.lock:
                if c.fpga is not f:raise RuntimeError('采集期间FPGA已断开')
                if elapsed>=30 and not switched:
                    write_probe(f,0);switched=True
                    r['switch_s']=time.monotonic()-start_t;r['phase']='已锁：反馈开启'
                snap=f.snapshot();power=c.meter.read_mw();elapsed=time.monotonic()-start_t
                # Both intervals use the same physical channel and calibration.
                r['rows'].append(dict(elapsed_s=elapsed,phase='closed' if switched else 'held',power_mw=power,adc_power_mw=cal.to_power(snap['adc_code']),adc_code=snap['adc_code'],dac_code=snap['dac_code'],status=snap['status']))
                c.state['fpga']=snap
                c.state['meter'].update(power_mw=power,sampled_at=time.time()*1000)
            time.sleep(.05)
    except Exception as exc:
        r['error']=str(exc)
    finally:
        with c.lock:
            try:
                write_probe(f,0);r['final']=f.snapshot();c.state['fpga']=r['final']
            except Exception as exc:r['error']+='；恢复反馈失败：'+str(exc)
            r['running']=False;r['phase']='采集失败' if r['error'] else '完成：30秒未锁 → 30秒已锁'
            r['held']=stats([x for x in r['rows'] if x['phase']=='held'])
            r['closed']=stats([x for x in r['rows'] if x['phase']=='closed'])
            path=Path(__file__).resolve().parent/'data'/'lock_comparison_556.json'
            try:path.write_text(json.dumps(r,ensure_ascii=False,indent=2),encoding='utf-8')
            except OSError as exc:r['error']+='；保存失败：'+str(exc)
