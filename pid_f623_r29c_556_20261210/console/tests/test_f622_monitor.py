import sys
import unittest
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from server import Controller, FPGA
from test_f620 import DualSerial


class MonitorSerial(DualSerial):
    def __init__(self, **kwargs):
        super().__init__(**kwargs)
        self.registers.update({0x34:0xf622, 1:0xa80, 0x2e:0, 0x2f:1000})
        self.raw, self.flags, self.bank = 21104, 0xb000, 0

    def write(self, frame):
        if frame[1:3] == bytes((1,0x2c)):
            self.bank = frame[3]
            self.writes.append(bytes(frame))
            if not self.bank:
                self.latched = self.raw
            self.registers[0x2c] = ((self.latched & 0x3ffff) >> 2 if self.bank == 0
                                    else self.flags | (self.latched & 3))
        else:
            super().write(frame)
            if frame[1:3] == bytes((1,0x2e)) and int.from_bytes(frame[3:5],'little') == 0xa510:
                self.registers[0x2e]=1
                self.registers[1]|=0x400


class F622Monitor(unittest.TestCase):
    def setUp(self):
        self.c=Controller(556)
        self.c.closed.set()
        self.c.thread.join()
        self.f=self.c.fpga=FPGA('COM99',MonitorSerial)
    def tearDown(self):
        self.c.close()
    def test_sample_true_voltage_without_changing_target(self):
        f=self.f
        self.assertEqual((f.firmware,f.read(0x2f)),('F622',1000))
        with patch('server.time.sleep'):
            r=self.c.sample_ch1()
        self.assertEqual(r['samples'],24)
        self.assertAlmostEqual(r['min_v'],2.01263427734375)
        self.assertEqual(r['max_v'],r['min_v'])
        self.assertEqual([x[2:5] for x in f.serial.writes],
                         [bytes((0x2c,i,0)) for _ in range(24) for i in (0,1)])
        self.assertEqual((f.read(0x2f),f.read(0x2e)),(1000,0))
    def test_signed_words_and_faults(self):
        for code,volts in [(0,0),(-131072,-12.5),(-1,-12.5/131072),(131071,12.5-12.5/131072)]:
            self.f.serial.raw=code
            self.assertEqual(self.f.ch1_voltage(),volts)
        for flags in [0,0xf000,0x9000]:
            self.f.serial.flags=flags
            with self.assertRaises(RuntimeError):self.f.ch1_voltage()
