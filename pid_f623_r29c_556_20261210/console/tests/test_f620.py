"""Exercise the F620 web adapter against its UART ABI. No hardware is opened."""
import sys
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from server import Controller, FPGA
from test_channels import FakeSerial


class DualSerial(FakeSerial):
    def __init__(self, **kwargs):
        super().__init__(**kwargs)
        self.registers.update({0:1, 1:0x280, 3:10671, 5:545, 0x18:10671, 0x2e:0,
                               0x2f:20000, 0x34:0xf620, 0x38:0x5031, 0x3f:0xa625})
    def write(self, frame):
        if frame[1] != 1:
            return super().write(frame)
        self.writes.append(bytes(frame))
        a,v,r = frame[2], int.from_bytes(frame[3:5],'little'), self.registers
        if a == 0x2e:
            if v in (0xd510,0xa510):
                r[1] = 0x880 if v==0xd510 else 0x280
                r[0x2f] = 0 if v==0xd510 else 20000
            r[0x2e] = int((v==0xa501 and bool(r[1]&0x200)) or (v==0xa510 and r[0x34]==0xf621))
        elif a == 0x2f and r[1]&0x800 and v<=40000:
            r[a]=v
            r[1]|=0x200
            if v in (0,1000,20000,40000):
                r[0x18]={0:8304,1000:8414,20000:10671,40000:13123}[v]
        else:
            r[a]=v
        r[1] = (r[1]&~0x400) | (0x400 if r[0x2e] and r[0x2f]>0 else 0)


class PowerControl(unittest.TestCase):
    def setUp(self):
        self.c=Controller(556)
        self.c.closed.set()
        self.c.thread.join()
        self.f=self.c.fpga=FPGA('COM99',DualSerial)
    def tearDown(self):
        self.c.close()
    def test_wait_and_source_isolation(self):
        f,c=self.f,self.c
        self.assertEqual(f.serial.writes,[])
        self.assertEqual((f.latest['target_mw'],f.latest['pi_enabled']),(20,False))
        with self.assertRaises(RuntimeError): c.target(30,None,None)
        self.assertEqual(f.serial.writes,[])
        c.select_source('digital')
        self.assertIsNone(f.snapshot()['target_mw'])
        with self.assertRaises(RuntimeError): c.set_pi(True)
        with self.assertRaises(ValueError): c.target(20,1,None,'ramp')
        c.target(20,None,None);self.assertFalse(f.snapshot()['armed'])
        c.set_pi(True);self.assertTrue(f.snapshot()['pi_enabled'])
        with self.assertRaises(ValueError): c.target(40.001,None,None)
        self.assertEqual(f.snapshot()['target_mw'],20)
        c.target(0,None,None);self.assertFalse(f.snapshot()['pi_enabled'])
        self.assertTrue(f.snapshot()['armed'])
        c.set_pi(False);self.assertFalse(f.snapshot()['armed'])
        c.select_source('analog')
        self.assertEqual((f.snapshot()['target_source'],f.snapshot()['target_mw']),('analog',20))
    def test_f621_connect_is_read_only_and_analog_selection_autoruns(self):
        class AutoSerial(DualSerial):
            def __init__(self, **kw):
                super().__init__(**kw)
                self.registers.update({0x34:0xf621, 1:0x680, 0x2e:1})
        f = FPGA('COM99', AutoSerial)
        try:
            self.assertEqual((f.firmware, f.latest['pi_enabled'], f.serial.writes), ('F621', True, []))
            f.select_source('digital')
            self.assertFalse(f.snapshot()['armed'])
            f.select_source('analog')
            self.assertTrue(f.snapshot()['pi_enabled'])
            f.set_pi(False)
            self.assertFalse(f.snapshot()['armed'])
        finally:
            f.close()

    def test_ramp_and_switch_cancels(self):
        c,f=self.c,self.f
        c.select_source('digital');c.target(0,None,None)
        with patch('server.time.monotonic',return_value=10): c.target(1,1,None,'ramp')
        with patch('server.time.monotonic',return_value=10.5): c.advance_ramp()
        self.assertEqual(f.read(0x2f),500)
        with patch('server.time.monotonic',return_value=11): c.advance_ramp()
        self.assertEqual(f.read(0x2f),1000)
        self.assertIsNone(c.ramp_job)
        c.target(40,1,None,'ramp');c.select_source('analog');self.assertIsNone(c.ramp_job)
    def test_wavelength_and_disturbance(self):
        c,f=self.c,self.f
        f.serial.registers[0x30]=1
        with self.assertRaises(RuntimeError): c.select_source('digital')
        self.assertEqual(f.serial.writes,[])
        c.fpga=None;c.wavelength=399
        with patch('server.FPGA',return_value=f), self.assertRaises(ValueError): c.connect_fpga('COM99')
        self.assertIsNone(c.fpga)
