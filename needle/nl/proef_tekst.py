"""De vragen uit ../proef.py; die mogen nooit in de training zitten."""
import os, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
def verboden():
    from proef import VRAGEN
    return {x.lower().strip(" .?!") for q in VRAGEN for x in q[2:4]}
