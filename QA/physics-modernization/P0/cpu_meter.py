"""Windows-only read-only process CPU observer for baseline.gd (user + kernel, seconds).
Measurement source is GetProcessTimes for the verified Godot process itself, not the console wrapper.
"""
import ctypes, os, threading, time
from ctypes import wintypes
from pathlib import Path
class Meter:
    def __init__(self, base, expected):
        self.base=Path(base);self.base.mkdir()
        self.expected=os.path.normcase(str(Path(expected).resolve()))
        self.halt=threading.Event()
        self.thread=threading.Thread(target=self.worker,daemon=True)
        self.thread.start()
    def close(self):
        self.halt.set();self.thread.join(1)
    def worker(self):
        kernel=ctypes.WinDLL('kernel32',use_last_error=True)
        kernel.OpenProcess.argtypes=[wintypes.DWORD,wintypes.BOOL,wintypes.DWORD]
        kernel.OpenProcess.restype=wintypes.HANDLE
        kernel.GetProcessTimes.argtypes=[wintypes.HANDLE]+[ctypes.POINTER(ctypes.c_uint64)]*4
        kernel.QueryFullProcessImageNameW.argtypes=[wintypes.HANDLE,wintypes.DWORD,wintypes.LPWSTR,ctypes.POINTER(wintypes.DWORD)]
        kernel.CloseHandle.argtypes=[wintypes.HANDLE]
        i=1
        while not self.halt.is_set():
            req=self.base/('request_'+str(i))
            try:
                fields=req.read_text(encoding='ascii').split()
            except (FileNotFoundError,PermissionError):
                fields=[]
            if len(fields)!=2:
                self.halt.wait(.001); continue
            h=kernel.OpenProcess(0x1000,False,int(fields[0]))
            value=-1.
            if h:
                try:
                    path=ctypes.create_unicode_buffer(32768);n=wintypes.DWORD(len(path))
                    ok=kernel.QueryFullProcessImageNameW(h,0,path,ctypes.byref(n))
                    if ok and os.path.normcase(str(Path(path.value).resolve()))==self.expected:
                        a,b,k,u=(ctypes.c_uint64() for _ in range(4))
                        if kernel.GetProcessTimes(h,*[ctypes.byref(v) for v in (a,b,k,u)]):
                            value=(k.value+u.value)/1e7
                finally: kernel.CloseHandle(h)
            p=self.base/('response_tmp_'+str(i));p.write_text(str(value),encoding='ascii');p.rename(self.base/('ack_'+str(i)));i+=1

