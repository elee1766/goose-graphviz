#!/usr/bin/env python3
"""Minimal zero-dependency Python ctypes binding & test for libgoose_graphviz.so."""
import ctypes
import json
import os
import sys

class GgvSlice(ctypes.Structure):
    _fields_ = [("data", ctypes.c_char_p), ("len", ctypes.c_int64)]

def make_slice(s: str) -> GgvSlice:
    b = s.encode("utf-8")
    return GgvSlice(b, len(b))

def main() -> None:
    here = os.path.dirname(os.path.abspath(__file__))
    lib = ctypes.CDLL(os.path.join(here, "libgoose_graphviz.so"))

    lib.goose_init.argtypes = [ctypes.c_int, ctypes.POINTER(ctypes.c_char_p)]
    lib.goose_exit.argtypes = []
    lib.ggv_dot_to_svg.argtypes = [GgvSlice, ctypes.c_int32, ctypes.POINTER(ctypes.c_int64)]
    lib.ggv_dot_to_svg.restype = ctypes.POINTER(ctypes.c_char)
    lib.ggv_dot_to_json.argtypes = [GgvSlice, ctypes.c_int32, ctypes.POINTER(ctypes.c_int64)]
    lib.ggv_dot_to_json.restype = ctypes.POINTER(ctypes.c_char)

    lib.goose_init(0, None)
    try:
        dot = "digraph Py { a -> b -> c; a -> c; }"
        out_len = ctypes.c_int64(0)
        ptr = lib.ggv_dot_to_svg(make_slice(dot), 0, ctypes.byref(out_len))
        svg = ctypes.string_at(ptr, out_len.value).decode("utf-8")
        assert "<svg " in svg and "</svg>" in svg

        ptr_j = lib.ggv_dot_to_json(make_slice(dot), 0, ctypes.byref(out_len))
        data = json.loads(ctypes.string_at(ptr_j, out_len.value).decode("utf-8"))
        assert len(data["nodes"]) == 3 and len(data["edges"]) == 3
        print(f"  [ok] Python ctypes FFI (svg={len(svg)}B, nodes={len(data['nodes'])}, w={data['width']:.1f}, h={data['height']:.1f})")
    finally:
        lib.goose_exit()

if __name__ == "__main__":
    main()
