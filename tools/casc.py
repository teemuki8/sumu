"""Minimal read-only access to a local WoW install's CASC storage through CascLib (ctypes).

Build CascLib (https://github.com/ladislav-zezula/CascLib) as a shared library and pass its path.
Files are opened by FileDataID; nothing is written to the game folder.
"""
import ctypes

CASC_OPEN_BY_FILEID = 3


class Casc:
    def __init__(self, lib_path, game_dir, product):
        self.lib = ctypes.CDLL(lib_path)
        lib = self.lib
        lib.CascOpenStorage.argtypes = [ctypes.c_char_p, ctypes.c_uint32, ctypes.POINTER(ctypes.c_void_p)]
        lib.CascOpenStorage.restype = ctypes.c_bool
        lib.CascOpenFile.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_uint32, ctypes.c_uint32, ctypes.POINTER(ctypes.c_void_p)]
        lib.CascOpenFile.restype = ctypes.c_bool
        lib.CascGetFileSize64.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_uint64)]
        lib.CascGetFileSize64.restype = ctypes.c_bool
        lib.CascReadFile.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_uint32, ctypes.POINTER(ctypes.c_uint32)]
        lib.CascReadFile.restype = ctypes.c_bool
        lib.CascCloseFile.argtypes = [ctypes.c_void_p]
        lib.CascCloseStorage.argtypes = [ctypes.c_void_p]
        lib.GetCascError.restype = ctypes.c_uint32
        self.handle = ctypes.c_void_p()
        params = f"{game_dir}*{product}".encode()
        if not lib.CascOpenStorage(params, 0, ctypes.byref(self.handle)):
            raise OSError(f"CascOpenStorage failed ({lib.GetCascError()}) for {params!r}")

    def read(self, file_data_id):
        lib = self.lib
        f = ctypes.c_void_p()
        if not lib.CascOpenFile(self.handle, ctypes.c_void_p(file_data_id), 0, CASC_OPEN_BY_FILEID, ctypes.byref(f)):
            return None
        try:
            size = ctypes.c_uint64()
            if not lib.CascGetFileSize64(f, ctypes.byref(size)):
                return None
            buf = ctypes.create_string_buffer(size.value)
            got = ctypes.c_uint32()
            if not lib.CascReadFile(f, buf, size.value, ctypes.byref(got)) or got.value != size.value:
                return None
            return buf.raw
        finally:
            lib.CascCloseFile(f)

    def close(self):
        if self.handle:
            self.lib.CascCloseStorage(self.handle)
            self.handle = None


def chunks(data, start=0, end=None):
    """Yields (magic, offset_of_payload, size) for the IFF-style chunks of a WDT/ADT file."""
    end = len(data) if end is None else end
    pos = start
    while pos + 8 <= end:
        magic = data[pos:pos + 4][::-1].decode("ascii", "replace")
        size = int.from_bytes(data[pos + 4:pos + 8], "little")
        yield magic, pos + 8, size
        pos += 8 + size
