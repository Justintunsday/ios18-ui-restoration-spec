"""Forward only mouse drags starting at the vPhone home indicator. Right-click to quit."""
import ctypes as C
from ctypes import wintypes as W
import queue
import sys
import threading
import tkinter as tk
from vphone_home import load_rpc

u = C.WinDLL("user32", use_last_error=True)
u.SetProcessDPIAware()
u.FindWindowW.restype = W.HWND
u.GetForegroundWindow.restype = W.HWND
title = "vPhone bottom edge bridge"
target = u.FindWindowW("SDL_app", "vphone-windows")
if not target or u.FindWindowW(None, title):
    sys.exit(0)
rpc = load_rpc()
rpc("methods.list")
root = tk.Tk()
root.title(title)
root.overrideredirect(True)
root.attributes("-alpha", 0.01)
root.geometry("1x1+0+0")
root.update_idletasks()
hwnd = u.GetAncestor(root.winfo_id(), 2)
u.SetWindowLongW(hwnd, -20, u.GetWindowLongW(hwnd, -20) | 0x00000080)
u.SetWindowLongPtrW(hwnd, -8, target)
u.ShowWindow(hwnd, 0)
events = queue.Queue()
drag = None
failed = threading.Event()


def forward():
    last = None
    while True:
        event = events.get()
        if event is None:
            break
        phase, x, y = event
        try:
            last = dict(phase=phase, x=x, y=y, normalized=True, edge=2)
            rpc("input.touch", last, timeout=3)
            if phase == "up":
                last = None
        except Exception:
            failed.set()
            break
    if last:
        try:
            rpc("input.touch", dict(last, phase="up"), timeout=3)
        except Exception:
            pass


def bounds():
    r, p = W.RECT(), W.POINT()
    u.GetClientRect(target, C.byref(r))
    u.ClientToScreen(target, C.byref(p))
    scale = min(r.right / 393, r.bottom / 852)
    w, h = round(393 * scale), round(852 * scale)
    return p.x + (r.right - w)//2, p.y + (r.bottom - h)//2, w, h


def send(phase, event):
    global drag
    if phase == "down":
        if drag or u.GetForegroundWindow() not in (hwnd, target):
            return
        drag = bounds()
        root.grab_set()
        u.SetCapture(root.winfo_id())
    if not drag:
        return
    left, top, w, h = drag
    x = min(1, max(0, (event.x_root - left) / max(1, w)))
    y = min(1, max(0, (event.y_root - top) / max(1, h)))
    # Keep the release responsive even on a slow vsock connection.
    if phase != "move" or events.qsize() < 2:
        events.put((phase, x, .998 if phase == "down" else y))
    if phase == "up":
        u.ReleaseCapture()
        root.grab_release()
        if u.GetForegroundWindow() == hwnd:
            u.SetForegroundWindow(target)
        drag = None


def update():
    if failed.is_set() or not u.IsWindow(target):
        root.quit()
        return
    if drag and u.GetCapture() != root.winfo_id():
        # Capture can be lost on Alt+Tab before Tk gets ButtonRelease.
        root.grab_release()
        root.quit()
        return
    if not drag:
        left, top, w, h = bounds()
        if u.GetForegroundWindow() in (target, hwnd) and not u.IsIconic(target) and w > 80:
            strip = max(5, round(h * 12 / 852))
            u.SetWindowPos(hwnd, 0, left+w//4, top+h-strip, w//2, strip, 0x0050)
        else:
            u.ShowWindow(hwnd, 0)
    root.after(75, update)


root.bind("<ButtonPress-1>", lambda e: send("down", e))
root.bind("<B1-Motion>", lambda e: send("move", e))
root.bind("<ButtonRelease-1>", lambda e: send("up", e))
root.bind("<Button-3>", lambda e: root.quit())
worker = threading.Thread(target=forward, daemon=True)
worker.start()
root.after(75, update)
try:
    root.mainloop()
finally:
    events.put(None)
    worker.join(4)
    root.destroy()
