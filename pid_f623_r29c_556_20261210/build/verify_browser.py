"""Real Edge UI -> local HTTP handler -> frame-level fake UART. No instruments."""
from pathlib import Path
import base64, json, socket, subprocess, sys, threading, time
from http.server import ThreadingHTTPServer
import requests, websocket
sys.path[:0] = [str(Path.cwd()/'console'), str(Path.cwd()/'console/tests')]
from server import Controller, Handler, FPGA
from test_f620 import DualSerial
ROOT=Path(__file__).resolve().parents[1]
OUT=Path(__file__).resolve().parent/'browser_f623';OUT.mkdir(exist_ok=True)
class TestHandler(Handler):
    old_service=False
    def do_GET(self):
        if self.path.startswith('/api/ports'):self.respond(200,{'ports':[]});return
        if self.path.startswith('/api/meters'):self.respond(200,{'meters':[]});return
        super().do_GET()
    def respond(self,status,payload):
        if self.old_service:payload={**payload,'target_modes':[]}
        super().respond(status,payload)
controllers={k:Controller(int(k)) for k in ('556','399')}
from test_f622_monitor import MonitorSerial
class AutoSerial(MonitorSerial):
    def __init__(self, **kw):
        super().__init__(**kw)
        self.raw=51211
        self.registers.update({0x34:0xf623,0x2f:20000, 0x2e:1, 1:0x680})
f=FPGA('COM99',AutoSerial)
controllers['556'].fpga=f
controllers['556'].state['fpga']=f.snapshot()
http=ThreadingHTTPServer(('127.0.0.1',0),TestHandler)
http.controllers=controllers;http.connection_lock=threading.RLock()
threading.Thread(target=http.serve_forever,daemon=True).start()
with socket.socket() as s:s.bind(('127.0.0.1',0));debug=s.getsockname()[1]
browser=subprocess.Popen([r'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe',
    '--headless=new','--disable-gpu','--no-first-run','--disable-extensions',
    f'--remote-debugging-port={debug}','--user-data-dir='+str(OUT/f'edge-{time.time_ns()}'),'about:blank'],
    stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,creationflags=subprocess.CREATE_NO_WINDOW)
counter=0;errors=[];checks=[];ws=None
try:
    for _ in range(100):
        try:
            pages=requests.get(f'http://127.0.0.1:{debug}/json',timeout=1).json()
            if pages:break
        except requests.RequestException:pass
        time.sleep(.1)
    ws=websocket.create_connection(next(p for p in pages if p['type']=='page')['webSocketDebuggerUrl'],timeout=15,suppress_origin=True)
    def call(method,params=None):
        global counter
        counter+=1;ident=counter
        ws.send(json.dumps({'id':ident,'method':method,'params':params or {}}))
        while True:
            m=json.loads(ws.recv())
            if m.get('method')=='Runtime.exceptionThrown':errors.append(m['params'])
            if m.get('id')==ident:
                assert 'error' not in m,m
                return m.get('result',{})
    def js(code):
        r=call('Runtime.evaluate',{'expression':code,'returnByValue':True,'awaitPromise':True})
        assert 'exceptionDetails' not in r,r
        return r['result'].get('value')
    def wait(code):
        for _ in range(100):
            if js(code):return
            time.sleep(.1)
        raise AssertionError((code,js('document.body.innerText.slice(-1800)')))
    call('Runtime.enable');call('Page.enable')
    call('Emulation.setDeviceMetricsOverride',{'width':1440,'height':1000,'deviceScaleFactor':1,'mobile':False})
    call('Page.navigate',{'url':f'http://127.0.0.1:{http.server_port}'})
    wait("document.querySelector('#fpga-strip')?.textContent.includes('COM99')")
    def click(id): js("document.getElementById("+json.dumps(id)+").click()")
    def contains(id, text): return "document.getElementById("+json.dumps(id)+").textContent.includes("+json.dumps(text)+")"
    wait(contains('source-readback','20.000 mW'))
    assert js("document.getElementById('apply-target').disabled")
    wait(contains('loop-status','闭环调节中'))
    wait(contains('source-behavior','20 kΩ'))
    assert not f.serial.writes
    click('source-digital')
    wait(contains('source-readback','等待有效目标'))
    assert js("document.getElementById('target-input').value==='' && document.getElementById('pi-toggle').disabled")
    js("document.getElementById('target-input').value='20';document.getElementById('target-input').dispatchEvent(new Event('input'));document.getElementById('setpoint-form').requestSubmit()")
    wait(contains('source-readback','20.000 mW'))
    assert not f.snapshot()['armed']
    click('read-ch1');wait(contains('ch1-volts','51211.00'))
    assert not f.snapshot()['armed'] and f.snapshot()['target_mw']==20
    click('pi-toggle');wait(contains('loop-status','闭环调节中'))
    wait("document.querySelector('#trend-svg path[stroke-dasharray]') !== null")
    click('stop-loop');wait(contains('loop-status','待机'))
    click('source-analog');wait(contains('source-readback','模拟 CH1'))
    assert js("document.getElementById('apply-target').disabled")
    assert f.snapshot()['armed']
    wait(contains('loop-status','闭环调节中'))
    call('Page.navigate',{'url':next(Path.cwd().glob('F623*.html')).as_uri()})
    wait("document.querySelector('#target')?.textContent==='20.000 mW'")
    assert js("document.querySelector('#cases').rows[0].innerText.includes('0.157 mW')")
    assert js("document.querySelector('#cases').rows[9].innerText.includes('40.000 mW')")
    js("document.getElementById('v').value=0.1;draw()")
    assert js("document.querySelector('#target').textContent==='0.400 mW'")
    js("ids.forEach((id,i)=>document.getElementById(id).value=[10,102410,51211,411][i]);fit()")
    assert js("!document.getElementById('cmd').hidden && document.getElementById('cmd').textContent.includes('--prepare')")
    js("document.getElementById('peak').value=21000;fit()")
    assert js("document.getElementById('cmd').hidden")
    for width in (390,1440):
        call('Emulation.setDeviceMetricsOverride',{'width':width,'height':915,'deviceScaleFactor':1,'mobile':width==390})
        assert js("document.documentElement.scrollWidth<=window.innerWidth")
    print('REVIEW_PASS nominal, low end, open, max, calibration and bad open-circuit rejection at 390/1440px')
    assert not errors,errors
    print('BROWSER_PASS boot, digital source, blank draft, apply only, arm, live target trace, stop, analog reselect; fixture UART only')
finally:
    if ws:ws.close()
    browser.terminate();browser.wait(timeout=15)
    http.shutdown();http.server_close()
    for c in controllers.values():c.close()
