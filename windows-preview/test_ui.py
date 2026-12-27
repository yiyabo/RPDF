"""Exercise the shipped Windows executable without adding test hooks to the reader."""
import ctypes as c
import os
from pathlib import Path
import sys
import time
from ctypes import wintypes as wt

from PIL import ImageGrab, ImageChops

if os.environ.get("RUNNER_ENVIRONMENT") != "github-hosted" or sys.platform != "win32":
    sys.exit("Only run on a disposable Windows runner")

u = c.windll.user32
u.SetProcessDPIAware()
u.SendMessageW.argtypes = [wt.HWND, wt.UINT, wt.WPARAM, wt.LPARAM]
u.SendMessageW.restype = wt.LPARAM
handle = int(sys.argv[1])
mode = sys.argv[2]
rect = wt.RECT()
assert u.GetClientRect(handle, c.byref(rect))
scale = u.GetDpiForWindow(handle) / 96
width, height = round(rect.right / scale), round(rect.bottom / scale)
out = Path("results")


def title():
    buf = c.create_unicode_buffer(512)
    u.GetWindowTextW(handle, buf, len(buf))
    return buf.value


def wait_for(expected):
    for _ in range(150):
        name = title()
        if expected in name and not name.endswith((" ...", " !")):
            time.sleep(0.14)
            return
        time.sleep(0.1)
    raise AssertionError((expected, title()))


def key(code):
    u.SendMessageW(handle, 0x100, code, 0)
    u.SendMessageW(handle, 0x101, code, 0)


def click(x, y, end=None):
    point = round(x*scale) | (round(y*scale) << 16)
    u.SendMessageW(handle, 0x201, 1, point)
    if end is not None:
        point = round(end*scale) | (round(y*scale) << 16)
        u.SendMessageW(handle, 0x200, 1, point)
    u.SendMessageW(handle, 0x202, 0, point)
    time.sleep(0.2)


def screenshot(name):
    # A handle can be visible before the desktop compositor has the first frame.
    for _ in range(50):
        frame = ImageGrab.grab(window=handle).convert("RGB")
        if frame.getcolors(256) is None:
            break
        time.sleep(0.15)
    frame.save(out / (name + ".png"))
    assert frame.getcolors(256) is None, "Empty " + name
    return frame


if mode == "ten":
    wait_for("(1/10)")
    for i in range(2, 11):
        key(0x75)  # F6
        wait_for(f"({i}/10)")
    screenshot("ten-tabs")
    key(0x75)
    wait_for("(1/10)")
elif mode == "large":
    screenshot("library-155")
elif mode == "large-check":
    field = u.FindWindowExW(handle, 0, "Edit", None)
    assert field
    term = c.create_unicode_buffer("155")
    u.SendMessageW(field, 0x000C, 0, c.addressof(term))
    time.sleep(0.2)
    key(13)
    wait_for("155  [1/2]")
    print("Selected and rendered the last entry in the large sample library")
elif mode == "ui":
    screenshot("home")
    click(326, 239)
    wait_for("[1/3]")
    first = screenshot("page1")
    key(0x27)
    wait_for("[2/3]")
    second = screenshot("page2")
    assert ImageChops.difference(first, second).crop((250, 180, 720, 550)).getbbox()
    click(width//2+132, 72)
    wait_for("[2/3]")
    zoomed = screenshot("zoom")
    assert ImageChops.difference(second, zoomed).crop((250, 180, 720, 550)).getbbox()
    key(0x1B)
    wait_for("RPDF Native")
    click(222, 210, 306)
    click(width-49, 327)
    cue = tuple(round(v * scale) for v in (width-320, 34, width-194, 57))
    before = ImageGrab.grab(window=handle).convert("RGB").crop(cue)
    click(92, height-73)
    after = screenshot("library-zh").crop(cue)
    assert ImageChops.difference(before, after).getbbox(), "Language toggle left the previous cue"
    click(88, 268)
    refreshed = screenshot("papers").crop(cue)
    assert not ImageChops.difference(after, refreshed).getbbox(), "Cue changed on next click"
    key(13)
    wait_for("[1/2]")
    key(0x75)
    wait_for("[2/3]")
    key(0x1B)
    wait_for("RPDF Native")
    click(88, 125)
    field = u.FindWindowExW(handle, 0, "Edit", None)
    assert field
    term = c.create_unicode_buffer("Shore")
    u.SendMessageW(field, 0x000C, 0, c.addressof(term))
    time.sleep(0.2)
    screenshot("search")
    key(13)
    wait_for("[1/1]")
    print("Verified page pixels, zoom, groups, tab position and search on the production binary")
elif mode == "handoff":
    click(width-88, 70)
elif mode == "reopen":
    shot = screenshot("restored")
    # Compare directly with the default rail colour and the white content margin.
    assert shot.getpixel((266, 65))[0] < 251 and shot.getpixel((322, 65))[0] > 250
else:
    raise ValueError(mode)
