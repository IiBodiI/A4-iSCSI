#!/usr/bin/python3
import os
from pathlib import Path
import sys
from tempfile import NamedTemporaryFile
from zipfile import ZipFile


destination = Path("/srv/bmu024-windows-backup")
if os.environ.get("SSH_ORIGINAL_COMMAND") != "upload":
    raise SystemExit("Only backup upload is accepted.")

limit = 160 * 1024 * 1024
temporary = None
try:
    with NamedTemporaryFile(dir=destination, delete=False) as stream:
        temporary = Path(stream.name)
        total = 0
        while chunk := sys.stdin.buffer.read(1024 * 1024):
            total += len(chunk)
            if total > limit:
                raise ValueError("Archive exceeds the Windows LUN backup size limit.")
            stream.write(chunk)
        stream.flush()
        os.fsync(stream.fileno())
    with ZipFile(temporary) as archive:
        if sum(entry.file_size for entry in archive.infolist()) > limit:
            raise ValueError("Uncompressed archive exceeds the backup size limit.")
        if archive.testzip() is not None:
            raise ValueError("Invalid archive.")
    temporary.replace(destination / "latest.zip")
    directory = os.open(destination, os.O_DIRECTORY)
    try:
        os.fsync(directory)
    finally:
        os.close(directory)
    print("PASS Windows backup received")
finally:
    if temporary is not None:
        temporary.unlink(missing_ok=True)
