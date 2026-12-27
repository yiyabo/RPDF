"""Build a large library with only the bundled pages, on a disposable runner."""
import copy
import hashlib
import json
import os
from pathlib import Path
import sys

if os.environ.get("RUNNER_ENVIRONMENT") != "github-hosted" or sys.platform != "win32":
    sys.exit("Requires a clean Windows runner")
root = Path(os.environ["LOCALAPPDATA"]) / "studio.zhijian.rpdf.desktop"
state = json.loads(Path("build/fixtures/pristine.json").read_text(encoding="utf-8-sig"))
originals = state["books"]
assert len(originals) == 3
state["groups"] = [{"id": "papers", "name": "论文", "color": 0}]
state["language"] = "zh"
state["books"] = []
for i in range(15):
    state["groups"].append({
        "id": f"group{i}", "parent": "papers",
        "name": f"{i+1:02d}    " + ["山的另一种时间", "留白与阅读节奏", "潮汐来信"][i%3],
        "color": i % 3
    })
for i in range(155):
    book = copy.deepcopy(originals[i % 3])
    file = root / "documents" / (book["id"] + ".pdf")
    # Whitespace after EOF gives each copy a distinct content address.
    data = file.read_bytes() + b"\n" * (i+1)
    book["id"] = hashlib.sha256(data).hexdigest()
    (root / "documents" / (book["id"] + ".pdf")).write_bytes(data)
    book["title"] = book["title"] + f"  ·  {i+1:03d}"
    book["groups"] = [f"group{i%15}"]
    book["star"] = i % 10 == 0
    state["books"].append(book)
state["current"] = state["books"][0]["id"]
Path("build/fixtures/large.json").write_text(json.dumps(state, ensure_ascii=False),encoding="utf-8")
