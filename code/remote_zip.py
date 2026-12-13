"""Read members of a remote ZIP over HTTP range requests, without downloading the whole file."""
import io
import urllib.request


class HttpRangeFile(io.RawIOBase):
    def __init__(self, url, block=8 << 20):
        self.url, self.pos, self.block = url, 0, block
        req = urllib.request.Request(url, method="HEAD")
        with urllib.request.urlopen(req) as r:
            self.size = int(r.headers["Content-Length"])
        self._buf_start, self._buf = 0, b""

    def seekable(self): return True
    def readable(self): return True
    def tell(self): return self.pos

    def seek(self, off, whence=0):
        self.pos = {0: off, 1: self.pos + off, 2: self.size + off}[whence]
        return self.pos

    def _fetch(self, start, n):
        end = min(self.size, start + n) - 1
        req = urllib.request.Request(self.url, headers={"Range": f"bytes={start}-{end}"})
        for attempt in range(5):
            try:
                with urllib.request.urlopen(req, timeout=120) as r:
                    return r.read()
            except Exception:
                if attempt == 4:
                    raise
        return b""

    def read(self, n=-1):
        if n is None or n < 0:
            n = self.size - self.pos
        if self.pos >= self.size or n == 0:
            return b""
        b0 = self.pos - self._buf_start
        if not (0 <= b0 and b0 + n <= len(self._buf)):
            self._buf_start, self._buf = self.pos, self._fetch(self.pos, max(n, self.block))
            b0 = 0
        out = self._buf[b0:b0 + n]
        self.pos += len(out)
        return out

    def readinto(self, b):
        data = self.read(len(b)); b[:len(data)] = data
        return len(data)
