"""Unit tests for fail-closed package checks and Android output parsers."""
from pathlib import Path
import unittest
from unittest.mock import patch
import xml.etree.ElementTree as ET

import gate
import check_game
import check_player


class GateTests(unittest.TestCase):
    def test_physical_device(self):
        with self.assertRaises(AssertionError):
            gate.Device('phone123',Path('.'),Path('.'))

    def test_wrong_checksum_before_adb(self):
        with patch.object(gate,'command') as run:
            with self.assertRaises(AssertionError):
                gate.identity(Path(__file__),Path('.'),3,gate.NEW,False)
            run.assert_not_called()

    def test_release_key_may_not_count_as_test(self):
        info = "package: name='dev.musicrumble' versionCode='3'"
        cert = 'Signer #1 certificate SHA-256 digest: '+gate.CERT
        with patch.object(gate,'command', side_effect=[info,cert]):
            with self.assertRaisesRegex(AssertionError,'disposable signer'):
                gate.identity(Path(__file__),Path('.'),3,gate.NEW,True)

    def test_document_grants(self):
        view="""  * UID 1234 holds:
    UriPermission{abc content://docs/item/1 [user 0]}
      targetPkg=dev.musicrumble
      mode=0x1 persisted=0x1
    UriPermission{abc content://docs/item/2 [user 0]}
      targetPkg=dev.musicrumble
      mode=0x1 persisted=0x0
  * UID 9999 holds:
    UriPermission{abc content://docs/item/3 [user 0]}
"""
        d=gate.Device('emulator-5592',None,None)
        d.uid='1234'
        with patch.object(d,'shell',return_value=view):
            self.assertEqual(d.grants(),{'content://docs/item/1'})

    def test_coordinates_and_text(self):
        view = ET.fromstring('<node text="" content-desc="Original lab" bounds="[20,30][280,80]"/>')
        device=gate.Device('emulator-5568',None,None)
        self.assertEqual(device.point(view),(150,55))
        self.assertEqual(device.label(view),'Original lab')

    def test_playback_ignores_history(self):
        device=gate.Device('emulator-5568',None,None)
        example='PlaybackActivityMonitor dump time\n players:\n  piid: 7 u/pid: 1234/456 state:started\n ducked players:\n  u/pid: 8765/998 state:started\n'
        with patch.object(device,'shell',return_value=example):
            self.assertTrue(check_game._active(device,'1234'))
            self.assertFalse(check_game._active(device,'8765'))
        with patch.object(device,'shell',return_value='not available'):
            with self.assertRaises(AssertionError):
                check_game._active(device,'1234')

    def test_position(self):
        device=gate.Device('emulator-5568',None,None)
        example='package=dev.musicrumble\nstate=PlaybackState {state=2, position=54000, speed=0.0}\nmetadata: size=5, description=Moss, Signal Lab'
        with patch.object(device,'shell',return_value=example):
            self.assertEqual(check_player._session(device,'Moss',2,53000,55000,0),54000)
            with self.assertRaises(AssertionError):
                check_player._session(device,'Frost',2,53000,55000,0)
            with self.assertRaises(AssertionError):
                check_player._session(device,'Moss',3,53000,55000,0)


if __name__=='__main__':
    unittest.main()
