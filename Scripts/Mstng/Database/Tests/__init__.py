"""Support sibling fixture imports during unittest discovery from the parent."""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
