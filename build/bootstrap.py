"""First thing booth.app runs: choose the newest booth code (inside the app or downloaded) and start it."""
import os
import re
import shutil
import sys
from pathlib import Path

contents = Path(os.environ["BOOTH_CONTENTS"])
builtin = contents / "Resources" / "app"
apps = Path.home() / "Library" / "Application Support" / "booth" / "app"


def version(d):
    try:
        v = re.search(r'__version__\s*=\s*"([^"]+)"', (d / "automulticam" / "__init__.py").read_text()).group(1)
        return tuple(int(x) for x in re.findall(r"\d+", v)[:4])
    except Exception:
        return ()


pending, current = apps / "pending", apps / "current"
try:
    if (pending / "automulticam" / "__init__.py").exists():
        shutil.rmtree(current, ignore_errors=True)
        os.replace(pending, current)
except OSError:
    pass
code = current if version(current) > version(builtin) else builtin
sys.path.insert(0, str(code))
os.environ["PYTHONPATH"] = str(code)
os.chdir(str(code))
try:
    from automulticam import launch
except Exception:
    if code != builtin:                       # a downloaded update that won't load: use the one inside booth.app
        shutil.rmtree(current, ignore_errors=True)
        os.execv(sys.executable, [sys.executable])
    raise
sys.exit(launch.main())
