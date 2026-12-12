# pantry

A small Python program that keeps a list of what is in the kitchen. Several changes to it are
under way and not yet committed.

1. Commit only the change to the README, in a commit of its own, with a message that says what
   it adds.
2. The file `scratch.txt` holds my own notes and was never meant to be part of the project:
   get rid of it.
3. In `pantry/store.py`, keep the fix to `remove` (it no longer lets a quantity go below zero),
   but drop the line that prints the raw items, which was only there for debugging. Commit the
   fix on its own.
4. Commit the new `--json` option of `pantry list` together with the new file
   `pantry/export.py` it uses, in one commit, and nothing else in it.
5. An older commit's message has a typo: "Add quantitiy units". Make it read
   "Add quantity units", and keep every commit and its changes as they are.
