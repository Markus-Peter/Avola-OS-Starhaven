#!/usr/bin/python3
"""A touchpad that Linux pretends to have. Waits, then swipes up with three fingers."""
import fcntl
import os
import struct
import time

SYN, KEY, ABS = 0, 1, 3
X, Y, SLOT, MT_X, MT_Y, MT_ID = 0x00, 0x01, 0x2F, 0x35, 0x36, 0x39
LEFT, TOUCH, ONE, TWO, THREE = 0x110, 0x14A, 0x145, 0x14D, 0x14E

pad = os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)
for event in (KEY, ABS):
    fcntl.ioctl(pad, 0x40045564, event)         # UI_SET_EVBIT
for key in (LEFT, TOUCH, ONE, TWO, THREE):
    fcntl.ioctl(pad, 0x40045565, key)           # UI_SET_KEYBIT
for prop in (0, 2):                             # a pointer, a pad that is one button
    fcntl.ioctl(pad, 0x4004556E, prop)          # UI_SET_PROPBIT
for axis, top, per_mm in ((X, 4000, 40), (Y, 2400, 40), (SLOT, 4, 0), (MT_X, 4000, 40), (MT_Y, 2400, 40), (MT_ID, 65535, 0)):
    fcntl.ioctl(pad, 0x40045567, axis)          # UI_SET_ABSBIT
    fcntl.ioctl(pad, 0x401C5504, struct.pack("=H2x6i", axis, 0, 0, top, 0, 0, per_mm))      # UI_ABS_SETUP
fcntl.ioctl(pad, 0x405C5503, struct.pack("=4H80sI", 3, 0x1234, 0x5678, 1, b"Test Touchpad", 0))     # UI_DEV_SETUP
fcntl.ioctl(pad, 0x5501)                        # UI_DEV_CREATE


def send(*events):
    for kind, code, value in (*events, (SYN, 0, 0)):
        os.write(pad, struct.pack("=qqHHi", 0, 0, kind, code, value))


time.sleep(4)
places = (1400, 2000, 2600)
down = [(KEY, TOUCH, 1), (KEY, THREE, 1), (ABS, X, places[0]), (ABS, Y, 1900)]
for slot, x in enumerate(places):
    down += [(ABS, SLOT, slot), (ABS, MT_ID, slot + 1), (ABS, MT_X, x), (ABS, MT_Y, 1900)]
send(*down)
time.sleep(0.1)
for step in range(1, 31):
    move = [(ABS, Y, 1900 - step * 45)]
    for slot in range(3):
        move += [(ABS, SLOT, slot), (ABS, MT_Y, 1900 - step * 45)]
    send(*move)
    time.sleep(0.012)
up = [(KEY, TOUCH, 0), (KEY, THREE, 0)]
for slot in range(3):
    up += [(ABS, SLOT, slot), (ABS, MT_ID, -1)]
send(*up)
time.sleep(4)
