"""The pictures a test kept, by their own names. $1: xcresulttool's export; $2: where they go."""
import json, pathlib, shutil, sys
src, out = map(pathlib.Path, sys.argv[1:3])
manifest = src / "manifest.json"
if manifest.exists():
    for test in json.loads(manifest.read_text()):
        for a in test.get("attachments", []):
            name = a.get("suggestedHumanReadableName", "").split("_")[0]
            if name[:1].isdigit():
                shutil.copy(src / a["exportedFileName"], out / f"{name}.png")
