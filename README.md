# smatter

Read and write front matter in shell scripts. One bash file, no dependency.
Run `./smatter CMD ...`, or `source smatter` to get a `smatter` function (nothing runs on source).

Install: copy `smatter` onto your `PATH`. Tests need [bats](https://github.com/bats-core/bats-core): `bats tests/`.

## Grammar

```sh
#!/bin/sh
#SBATCH -c 4
#---
#title: read the counters
# A comment: "#", a space, any text.
#hosts: node01
#---
echo script goes here
```

1. The block opens and closes with a line that is exactly `#---`. It comes before the first line that is not a comment or blank. Shebang and `#SBATCH` lines before it are not part of it.
2. Inside, each line is `#key: value` (key `[a-z][a-z0-9_-]*`, no space after `#`), `# any text`, or `#` alone. Any other line is an error.
3. A key appears at most once. ASCII only, no NUL, at most 512 bytes a line, at most 64 lines in the block. Only one block.

## Commands

Commands that change a file write the result to stdout. With `-i` they edit the file in place (temp file in the same folder, then `mv`; the mode is kept).

| Command | Does |
|---|---|
| `smatter extract FILE` | `key: value` lines (comments dropped) to stdout. |
| `smatter inject [-i] FM.yml FILE` | Put `FM.yml` (each line gets a `#`) in a new block after the shebang and scheduler lines. `FM.yml` of `-` is stdin. Fails if the file has a block. |
| `smatter validate FILE` | Exit 0 if valid (no block is valid). Else exit 1 and one line per error: `FILE:LINE: message` on stdout. |
| `smatter add [-i] "k: v"... FILE` | Add keys; an existing key is left alone. Creates the block if none. |
| `smatter set [-i] "k: v"... FILE` | As `add`, but an existing key is replaced in place. |
| `smatter rm [-i] KEY... FILE` | Remove keys. A missing key is not an error. |
| `smatter get KEY FILE` | The value of one key. Exit 2 and no output if missing. |
| `smatter split FILE` | The block to stderr, the rest of the script to stdout. |

Every command that reads a block validates it first and exits 1 with the errors on stderr. A change that would make an invalid block is refused and nothing is written. Usage errors exit 64.

## Tests

`bats tests/`. The golden cases in `tests/cases/` are pairs `NAME.sh` and `NAME.expect`. `.expect` holds the `validate` output (run from inside `tests/cases/`, so file names are bare) and a last line `exit: N`. The `.expect` files were produced by this tool and read by hand once; a second parser must match them.

## Choices

Where the spec was silent, the simplest reading:

- A trailing CR is ignored when parsing (CRLF files are valid). Lines this tool writes end in LF; lines it does not touch keep their bytes.
- `#key:` (empty value) is valid. `#key:value` (no space) is an error. The value is everything after the first `: `, so `#title: a: b` has value `a: b`.
- A blank line inside the block is an error (it is not `#`).
- Closing `#---` must be exact: `#--- ` with trailing text is a bad line, and the block is then unclosed.
- Any `#---` line outside the one valid block is an error: "second front matter block" if a block exists, "front matter after the first command" if the line comes after code.
- NUL is an error on any line of the file. Non-ASCII, 512-byte and 64-line limits apply to lines inside the block only. The 64-line count excludes the two `#---` lines.
- `inject` and a first `add`/`set` skip leading lines that start with `#!` (shebang, sbang) or `#SBATCH`, `#$`, `#PBS`, `#BSUB`, then place the block. They stop at the first other line, blank or not.
- `split` sends both `#---` lines to stderr as `---`, and block lines with the leading `#` removed (a comment keeps its leading space). Neither delimiter appears on stdout. A file with no block goes to stdout unchanged.
- `rm` of the last key leaves an empty block (`#---` twice).
- `extract` drops comment lines. `get` of a key in an invalid file exits 1, not 2.
- A missing final newline is kept by every command.
- A symlink given to `-i` is replaced by a regular file (the `mv` swaps the link); no special handling.
- `validate` prints errors on stdout; every other command prints them on stderr.
