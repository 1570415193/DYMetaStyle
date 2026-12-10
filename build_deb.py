#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
纯 Python 打包 Roothide 兼容 .deb（无需 dpkg/Theos，结构与 HJJHelper_roothide.deb 完全一致）
"""
import os, io, time, tarfile, gzip, lzma, math

VERSION = "1.0.0"
PKG_ID = "com.custom.dymetastyle"
PKG_NAME = "DYMetaStyle"
DYLIB_PATH = "build/DYMetaStyle.dylib"
PLIST_PATH = "DYMetaStyle.plist"
OUT_DEB = f"build/DYMetaStyle_v{VERSION}_roothide.deb"

def add_dir(tf, path, mtime):
    ti = tarfile.TarInfo(path)
    ti.type = tarfile.DIRTYPE
    ti.mode = 0o755
    ti.uid = 0
    ti.gid = 0
    ti.uname = "root"
    ti.gname = "wheel"
    ti.mtime = mtime
    tf.addfile(ti)

def add_file(tf, arcname, content, mode, mtime):
    ti = tarfile.TarInfo(arcname)
    ti.type = tarfile.REGTYPE
    ti.mode = mode
    ti.uid = 0
    ti.gid = 0
    ti.uname = "root"
    ti.gname = "wheel"
    ti.size = len(content)
    ti.mtime = mtime
    tf.addfile(ti, io.BytesIO(content))

def make_ar_entry(name, content, mtime):
    name_f = f"{name:<16}".encode("ascii")
    mtime_f = f"{mtime:<12}".encode("ascii")
    uid_f = b"0     "
    gid_f = b"0     "
    mode_f = b"100644  "
    size_f = f"{len(content):<10}".encode("ascii")
    hdr = name_f + mtime_f + uid_f + gid_f + mode_f + size_f + b"`\n"
    assert len(hdr) == 60
    out = bytearray(hdr)
    out.extend(content)
    if len(content) % 2 == 1:
        out.extend(b"\n")
    return bytes(out)

def main():
    mtime = int(time.time())
    with open(DYLIB_PATH, "rb") as f:
        dylib_bytes = f.read()
    with open(PLIST_PATH, "rb") as f:
        plist_bytes = f.read()

    installed_kb = max(4, math.ceil((len(dylib_bytes) + len(plist_bytes)) / 1024))

    control_text = (
        f"Package: {PKG_ID}\n"
        f"Name: {PKG_NAME}\n"
        f"Version: {VERSION}\n"
        f"Architecture: iphoneos-arm64e\n"
        f"Description: 抖音发布时间与属地样式辅助插件（亮翠绿字体 + 去除 IP属地：前缀，无视主插件混淆）\n"
        f"Maintainer: User\n"
        f"Author: User\n"
        f"Section: Tweaks\n"
        f"Depends: firmware (>= 14.0)\n"
        f"Installed-Size: {installed_kb}\n"
    ).encode("utf-8")

    # 1. control.tar.gz
    ctrl_tar_buf = io.BytesIO()
    with tarfile.open(fileobj=ctrl_tar_buf, mode="w", format=tarfile.USTAR_FORMAT) as tf:
        add_dir(tf, ".", mtime)
        add_file(tf, "./control", control_text, 0o644, mtime)
    ctrl_gz = gzip.compress(ctrl_tar_buf.getvalue(), mtime=mtime)

    # 2. data.tar.lzma
    data_tar_buf = io.BytesIO()
    with tarfile.open(fileobj=data_tar_buf, mode="w", format=tarfile.USTAR_FORMAT) as tf:
        add_dir(tf, ".", mtime)
        add_dir(tf, "Library", mtime)
        add_dir(tf, "Library/MobileSubstrate", mtime)
        add_dir(tf, "Library/MobileSubstrate/DynamicLibraries", mtime)
        add_file(tf, "Library/MobileSubstrate/DynamicLibraries/DYMetaStyle.dylib", dylib_bytes, 0o755, mtime)
        add_file(tf, "Library/MobileSubstrate/DynamicLibraries/DYMetaStyle.plist", plist_bytes, 0o644, mtime)
    data_lzma = lzma.compress(data_tar_buf.getvalue(), format=lzma.FORMAT_ALONE)

    # 3. Assemble ar (.deb)
    deb_buf = bytearray(b"!<arch>\n")
    deb_buf.extend(make_ar_entry("debian-binary", b"2.0\n", mtime))
    deb_buf.extend(make_ar_entry("control.tar.gz", ctrl_gz, mtime))
    deb_buf.extend(make_ar_entry("data.tar.lzma", data_lzma, mtime))

    os.makedirs(os.path.dirname(OUT_DEB), exist_ok=True)
    with open(OUT_DEB, "wb") as f:
        f.write(deb_buf)
    print(f"[OK] Built {OUT_DEB} ({len(deb_buf)} bytes, dylib={len(dylib_bytes)} bytes)")

if __name__ == "__main__":
    main()
