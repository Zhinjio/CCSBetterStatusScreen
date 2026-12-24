"""Build Dist/BetterStatusScreen-test.zip from Mod/BetterStatusScreen, for installing through Vortex. With --release the
zip is named after the version instead, such as BetterStatusScreen-1.0.0.zip.

The zip uses the full game path (CashCleanerSimulator/Binaries/Win64/ue4ss/Mods/...) so Vortex
installs it in place. The test name stays the same between builds, so Vortex offers to replace the old one.
"""
import argparse
import os
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MOD = os.path.join(ROOT, "Mod")

parser = argparse.ArgumentParser(description="Build the mod's zip in Dist/.")
parser.add_argument("--release", action="store_true", help="name the zip after VERSION.txt")
name = "test"
if parser.parse_args().release:
    with open(os.path.join(MOD, "BetterStatusScreen", "VERSION.txt"), encoding="utf-8") as f:
        name = f.read().strip()
OUT = os.path.join(ROOT, "Dist", f"BetterStatusScreen-{name}.zip")
PREFIX = "CashCleanerSimulator/Binaries/Win64/ue4ss/Mods/"

os.makedirs(os.path.dirname(OUT), exist_ok=True)
with zipfile.ZipFile(OUT, "w", zipfile.ZIP_DEFLATED) as z:
    for root, _, files in os.walk(os.path.join(MOD, "BetterStatusScreen")):
        for f in sorted(files):
            path = os.path.join(root, f)
            z.write(path, PREFIX + os.path.relpath(path, MOD).replace(os.sep, "/"))
print("wrote", OUT)
