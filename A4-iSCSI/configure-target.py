#!/usr/bin/env python3
import argparse
import os
from pathlib import Path

from rtslib_fb import FabricModule, FileIOStorageObject, LUN, MappedLUN
from rtslib_fb import NetworkPortal, NodeACL, RTSRoot, TPG, Target

PREFIX = "iqn.2026-12.edu.beu:bmu024."
DATA = Path("/var/lib/bmu024-iscsi")


def configure(name, size_mib, initiators):
    image = DATA / f"{name}.img"
    size = size_mib * 1024**2
    if not image.exists():
        with image.open("xb") as volume:
            volume.truncate(size)
    if image.stat().st_size != size:
        raise ValueError(f"Unexpected size of {image}")
    storage = FileIOStorageObject(f"bmu024_{name}", str(image), size, write_back=False)
    target = Target(FabricModule("iscsi"), PREFIX + name)
    tpg = TPG(target, 1)
    tpg.set_attribute("generate_node_acls", 0)
    tpg.set_attribute("authentication", 0)
    lun = LUN(tpg, 0, storage)
    for node in initiators:
        MappedLUN(NodeACL(tpg, node), 0, lun)
    NetworkPortal(tpg, "192.168.101.6", 3260)
    tpg.enable = True


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("client1")
    parser.add_argument("client2")
    parser.add_argument("second_linux")
    args = parser.parse_args()
    os.umask(0o077)
    DATA.mkdir(exist_ok=True, mode=0o700)
    configure("linux", 256, [args.client1])
    configure("windows", 128, [args.client2])
    configure("interrupt", 96, [args.client1])
    configure("shared-scratch", 64, [args.client1, args.second_linux])
    configure("backup", 128, [args.client1])
    RTSRoot().save_to_file()


if __name__ == "__main__":
    main()
