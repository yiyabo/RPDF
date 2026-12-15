"""Record the installed app on a fresh hosted runner using only the bundled examples."""
import os
import sys

from PIL import ImageGrab

if os.environ.get("GITHUB_ACTIONS") != "true" or os.environ.get("RUNNER_ENVIRONMENT") != "github-hosted":
    sys.exit("Window checks must run on a GitHub-hosted runner")

if sys.platform == "win32":
    # Capture the installed RPDF window only. WebView2 composition may be
    # unavailable for capture on a non-interactive Windows Server desktop.
    handle = int(sys.argv[1])
    if not handle:
        sys.exit("No RPDF window")
    frame = ImageGrab.grab(window=handle)
elif sys.platform == "linux" and sys.argv[1] == "xvfb":
    # The packaging script starts a private virtual display for this process.
    frame = ImageGrab.grab(xdisplay="")
else:
    sys.exit("Unsupported test session")

if frame.getcolors(256) is not None:
    if sys.platform == "linux":
        sys.exit("Installed reader is blank")
    print("Windows did not expose composed WebView pixels for capture")
else:
    frame.save("out/RPDF-" + sys.platform + ".png")
