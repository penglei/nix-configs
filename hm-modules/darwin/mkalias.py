#!/usr/bin/python3
"""Create a macOS alias file without driving Finder through AppleScript.

    mkalias.py <target> <alias-path>

Equivalent to Finder's "Make Alias" as far as LaunchServices is concerned:
the result is a `com.apple.alias-file` that Spotlight, `open`, Dock and
Finder all resolve to the target bundle. It differs from a Finder-made alias
in one way: the kernel does not transparently follow `<alias>/Contents/...`
paths. That only matters if you exec through the alias instead of launching
the app, and `open` / LaunchServices never do that.

Built on Foundation's bookmark API (the Carbon FSCreateAlias* calls were
removed from recent macOS). No AppleEvents, so no Automation (TCC) prompt and
it works from any terminal, including unattended SSH / agent sessions.
Requires Apple's /usr/bin/python3; nixpkgs python may not link the frameworks.
"""
import ctypes
import os
import sys

objc = ctypes.CDLL("/usr/lib/libobjc.A.dylib")

c_void_p = ctypes.c_void_p
c_char_p = ctypes.c_char_p
NSURLBookmarkCreationSuitableForBookmarkFile = 1 << 10

objc.objc_getClass.restype = c_void_p
objc.objc_getClass.argtypes = [c_char_p]
objc.sel_registerName.restype = c_void_p
objc.sel_registerName.argtypes = [c_char_p]


def die(msg):
    sys.stderr.write(f"mkalias: {msg}\n")
    sys.exit(1)


def cls(name):
    c = objc.objc_getClass(name.encode())
    if not c:
        die(f"ObjC class {name} not found")
    return c


def send(target, sel_name, restype=c_void_p, argtypes=None, *args):
    """objc_msgSend with an explicit return / argument signature."""
    objc.objc_msgSend.restype = restype
    objc.objc_msgSend.argtypes = [c_void_p, c_void_p] + (argtypes or [])
    return objc.objc_msgSend(target, objc.sel_registerName(sel_name.encode()), *args)


def nsstr(s):
    return send(cls("NSString"), "stringWithUTF8String:", c_void_p, [c_char_p], s.encode("utf-8"))


def file_url(path, is_dir):
    return send(cls("NSURL"), "fileURLWithPath:isDirectory:", c_void_p,
                [c_void_p, ctypes.c_bool], nsstr(path), is_dir)


def nserror_desc(err):
    if not err:
        return "unknown error"
    desc = send(err, "localizedDescription", c_void_p, [])
    cstr = send(desc, "UTF8String", c_char_p, [])
    return cstr.decode("utf-8", "replace") if cstr else "unknown error"


def make_alias(target, alias_path):
    if not os.path.exists(target):
        die(f"target does not exist: {target}")
    parent = os.path.dirname(alias_path) or "."
    if not os.path.isdir(parent):
        die(f"alias directory does not exist: {parent}")
    if os.path.lexists(alias_path):
        die(f"alias path already exists: {alias_path}")

    url = file_url(target, os.path.isdir(target))
    if not url:
        die(f"could not build URL for {target!r}")

    err = c_void_p(0)
    data = send(url, "bookmarkDataWithOptions:includingResourceValuesForKeys:relativeToURL:error:",
                c_void_p, [ctypes.c_ulong, c_void_p, c_void_p, ctypes.POINTER(c_void_p)],
                NSURLBookmarkCreationSuitableForBookmarkFile, None, None, ctypes.byref(err))
    if not data:
        die(f"bookmarkDataWithOptions({target!r}) failed: {nserror_desc(err.value)}")

    dest = file_url(alias_path, False)
    # Class method: +[NSURL writeBookmarkData:toURL:options:error:]
    ok = send(cls("NSURL"), "writeBookmarkData:toURL:options:error:", ctypes.c_bool,
              [c_void_p, c_void_p, ctypes.c_ulong, ctypes.POINTER(c_void_p)],
              data, dest, 0, ctypes.byref(err))
    if not ok:
        die(f"writeBookmarkData({alias_path!r}) failed: {nserror_desc(err.value)}")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        die("usage: mkalias.py <target> <alias-path>")
    make_alias(sys.argv[1], sys.argv[2])
