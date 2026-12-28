#!/usr/bin/env python3
"""Write the golden cases for the CISO rules P1-P4 (homelab #525 actions design).

Files with control bytes are easier to write from here than by hand. The expected text of each
case is written here from the rule, not by running smatter. Run: python3 -I tests/make_cases.py
"""
from pathlib import Path

CASES = Path(__file__).parent / "cases"
WANT = "(want '#key: value', '# text' or '#')"
OPEN_ERR = "line starts with '#---' but is not exactly '#---'"
HEAD = b"#!/bin/sh\n#---\n"
FM = b"#title: demo\n#hosts: node01\n"
TAIL = b"#---\necho hi\n"


def put(name, data, expect_lines, code):
    (CASES / f"{name}.sh").write_bytes(data)
    out = "".join(f"{name}.sh:{e}\n" for e in expect_lines) + f"exit: {code}\n"
    (CASES / f"{name}.expect").write_text(out)


def bad_in_block(name, line, msg):
    """A block whose line 3 is the bad line; it is the only error."""
    put(name, HEAD + line + b"\n#hosts: node01\n" + TAIL, [f"3: {msg}"], 1)


# P2: a byte under 0x20, 0x7f, or over 0x7e is an error inside the block
bad_in_block("err-char-cr", b"#title: a\rb", "control byte")
bad_in_block("err-char-cr-line-end", b"#title: demo\r", "control byte")
bad_in_block("err-char-del", b"#title: a\x7fb", "control byte")
bad_in_block("err-char-esc", b"#title: a\x1bb", "control byte")
bad_in_block("err-char-ff", b"#title: a\x0cb", "control byte")
bad_in_block("err-char-vt", b"#title: a\x0bb", "control byte")
bad_in_block("err-char-fs-1c", b"#title: a\x1cb", "control byte")
bad_in_block("err-char-tab", b"#title: a\tb", "control byte")
bad_in_block("err-char-in-comment", b"# a\x0bb", "control byte")
bad_in_block("err-char-vt-hides-key", b"#title: x\x0b#class: change", "control byte")

# P3: shape of a block line
bad_in_block("err-shape-lead-space", b"#title:  demo", f"bad line in block {WANT}")
bad_in_block("err-shape-trail-space", b"#title: demo ", f"bad line in block {WANT}")
bad_in_block("err-shape-long-key", b"#" + b"k" * 33 + b": x", f"bad line in block {WANT}")
bad_in_block("err-empty-value", b"#title:", f"bad line in block {WANT}")

# P1: a file over 64 KiB is refused before it is parsed; exactly 64 KiB is read
big = HEAD + FM + TAIL
big += b"#" * (65537 - len(big))
assert len(big) == 65537
put("err-64-kib-plus-1", big, ["0: file is larger than 64 KiB"], 1)
put("valid-64-kib", big[:65536], [], 0)

# P4: where the block opens; a near miss of the opening line is an error
put("err-open-with-cr", b"#!/bin/sh\n#---\r\n" + FM + TAIL, [f"2: {OPEN_ERR}"], 1)
put("err-dashx-before-open", b"#!/bin/sh\n#---x\n#---\n" + FM + TAIL, [f"2: {OPEN_ERR}"], 1)
put("err-close-with-cr", HEAD + FM + b"#---\r\necho\n",
    ["5: control byte", f"6: bad line in block {WANT}", "2: unclosed block (no closing '#---')"], 1)
put("err-opens-on-line-21", b"#!/bin/sh\n" + b"# c\n" * 19 + b"#---\n" + FM + TAIL,
    ["21: block opens after line 20"], 1)
put("valid-opens-on-line-20", b"#!/bin/sh\n" + b"# c\n" * 18 + b"#---\n" + FM + TAIL, [], 0)

# P2: the body after the block may hold anything, a NUL too.
# CISO note 1: a '#---x' line after the closing line is no error; only an exact '#---' is.
put("valid-body-anything", HEAD + FM + TAIL
    + b"echo \x0b\x0c\x1c\r\x00 caf\xc3\xa9 \x7f\n#---x\n# #---\necho '#---'\n", [], 0)
put("valid-dashx-after-close", HEAD + FM + TAIL + b"#---x\n", [], 0)
