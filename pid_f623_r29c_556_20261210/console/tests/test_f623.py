import unittest
from unittest.mock import patch
from test_f622_monitor import MonitorSerial, Controller, FPGA

class CompensatedSerial(MonitorSerial):
    def __init__(self, **kw):
        super().__init__(**kw)
        self.registers.update({0x34:0xf623,1:0x680,0x2e:1,0x2f:20000})
        self.raw=51211

class F623Tests(unittest.TestCase):
    def setUp(self):
        self.c=Controller(556)
        self.c.closed.set()
        self.c.thread.join()
        self.f=self.c.fpga=FPGA('COM99',CompensatedSerial)
    def tearDown(self):
        self.c.close()
    def test_adc_is_raw_and_target_is_compensated(self):
        f=self.f
        self.assertEqual(f.serial.writes,[])
        self.assertEqual((f.firmware,f.latest['target_mw']),('F623',20))
        with patch('server.time.sleep'):
            v=self.c.sample_ch1()
        self.assertAlmostEqual(v['mean_v'],51211*12.5/131072)
        self.assertEqual(v['mean_code'],51211)
        self.assertEqual(v['max_code'],51211)
        self.assertTrue(all(w[2]==0x2c for w in f.serial.writes))
        f.select_source('digital')
        self.c.target(20,None,None)
        self.assertEqual(f.read(0x2f),20000)
        f.select_source('analog')
        self.assertTrue(f.snapshot()['armed'])
