#!/usr/bin/env python3
import argparse
import asyncio
import hashlib
from pathlib import Path


async def probe(host, file):
    _, writer = await asyncio.wait_for(asyncio.open_connection(host, 3260), timeout=5)
    writer.close()
    await writer.wait_closed()
    if file is not None:
        contents = await asyncio.to_thread(file.read_bytes)
        print(f"{hashlib.sha256(contents).hexdigest()}  {file}", flush=True)


async def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--host", default="192.168.101.6")
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--monitor", action="store_true")
    mode.add_argument("--file", type=Path)
    args = parser.parse_args()
    await probe(args.host, args.file)
    if args.monitor:
        print("iSCSI TCP listener reachable", flush=True)
        while True:
            await asyncio.sleep(60)
            await probe(args.host, None)


if __name__ == "__main__":
    asyncio.run(main())
