"""Build Dist/BetterStatusScreen-test.zip from Mod/BetterStatusScreen, for installing through Vortex.

The zip uses the full game path (CashCleanerSimulator/Binaries/Win64/ue4ss/Mods/...) so Vortex
installs it in place. The name stays the same between builds, so Vortex offers to replace the old one.
"""
import os
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MOD = os.path.join(ROOT, "Mod")
OUT = os.path.join(ROOT, "Dist", "BetterStatusScreen-test.zip")
PREFIX = "CashCleanerSimulator/Binaries/Win64/ue4ss/Mods/"

os.makedirs(os.path.dirname(OUT), exist_ok=True)
with zipfile.ZipFile(OUT, "w", zipfile.ZIP_DEFLATED) as z:
    for root, _, files in os.walk(os.path.join(MOD, "BetterStatusScreen")):
        for f in sorted(files):
            path = os.path.join(root, f)
            z.write(path, PREFIX + os.path.relpath(path, MOD).replace(os.sep, "/"))
print("wrote", OUT)
