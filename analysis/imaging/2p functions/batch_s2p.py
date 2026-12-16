import os
import shutil
import traceback
from pathlib import Path

import suite2p

IN_DIR = Path(r"F:\Judit\2P Data\121326_172E4\acq4")   # folder with many .sbx + .mat pairs
OUT_DIR = Path(r"F:\Judit\2P Data\121326_172E4\acq4\suitebatchtest")         # one subfolder per recording gets created here
STAGE_DIR = OUT_DIR / "_staging"

# ---- shared parameters for every recording ----
ops = suite2p.default_ops()
ops.update({
    "input_format": "sbx",
    "nplanes": 1,
    "nchannels": 2,          # red + green
    "functional_chan": 1,    # 1-based: which channel is your activity channel
    "fs": 10.0,              # set to your actual frame rate
    "tau": 1.0,              # indicator-dependent
    "do_registration": 1,
    "nonrigid": True,
    "roidetect": True,
    "delete_bin": False,     # keep registered binaries if you want to inspect them
})

def stage(sbx: Path) -> Path:
    """Make a folder containing only this recording (hardlink, falling back to copy)."""
    d = STAGE_DIR / sbx.stem
    if d.exists():
        shutil.rmtree(d)
    d.mkdir(parents=True)
    for f in (sbx, sbx.with_suffix(".mat")):
        if not f.exists():
            raise FileNotFoundError(f"Missing {f}")
        try:
            os.link(f, d / f.name)          # no extra disk space, no admin needed on NTFS
        except OSError:
            shutil.copy2(f, d / f.name)     # different drive, etc.
    return d

failed = []
for sbx in sorted(IN_DIR.glob("*.sbx"))[:1]:
    out = OUT_DIR / sbx.stem
    if (out / "suite2p" / "plane0" / "stat.npy").exists():
        print(f"Skipping {sbx.stem} (already processed)")
        continue

    print(f"=== Processing {sbx.stem} ===")
    try:
        staged = stage(sbx)
        db = {
            "data_path": [str(staged)],
            "save_path0": str(out),
        }
        suite2p.run_s2p(ops=ops, db=db)
    except Exception:
        traceback.print_exc()
        failed.append(sbx.stem)
    finally:
        shutil.rmtree(STAGE_DIR / sbx.stem, ignore_errors=True)

shutil.rmtree(STAGE_DIR, ignore_errors=True)
print("Done. Failed:", failed or "none")