# smatter

Read and write front matter in shell scripts. One bash file, no dependency.
Run `./smatter CMD ...`, or `source smatter` to get a `smatter` function (nothing runs on source).

Install: copy `smatter` onto your `PATH`. Tests need [bats](https://github.com/bats-core/bats-core): `bats tests/`.

## Grammar

```sh
#!/bin/sh
#---
#title: read the counters
# A comment: "#", a space, any text.
#hosts: node01
#---
#SBATCH -c 4

echo script goes here
```

1. The block opens and closes with a line that is exactly `#---`. It opens in the first 20 lines, before the first line that is not a comment or an empty line. A line that starts with `#---` but is not exact (`#---x`, `#--- `, `#---` with a CR) before the opening line is an error. The file is at most 64 KiB.
2. Inside, each line is `#key: value` (key `[a-z][a-z0-9_-]{0,31}`, one space after the colon, a value that is not empty and has no leading or trailing space), `# any text`, or `#` alone. Any other line is an error.
3. A key appears at most once. Inside the block every byte is 0x20 to 0x7e (no CR, tab, NUL, DEL), at most 512 bytes a line, at most 64 lines. Only one block. The body after the block may hold anything.

These rules equal the reference Python parser, which is the authority. `smatter validate` is advice for authors.

## Commands

Commands that change a file write the result to stdout. With `-i` they edit the file in place (temp file in the same folder, then `mv`; the mode is kept). On a symlink, `-i` replaces the link with a plain file and leaves the target unchanged.

| Command | Does |
|---|---|
| `smatter extract FILE` | `key: value` lines (comments dropped) to stdout. |
| `smatter inject [-i] [-f\|--force] FM.yml FILE` | Put `FM.yml` (each line gets a `#`) in a new block after the shebang and scheduler lines. `FM.yml` of `-` is stdin. Fails if the file has a block, unless `-f` or `--force`: then the old block is replaced. |
| `smatter clear [-i] FILE` | Remove the block. A file with no block is written unchanged, exit 0. |
| `smatter validate FILE` | Exit 0 if valid (no block is valid). Else exit 1 and one line per error: `FILE:LINE: message` on stdout. |
| `smatter add [-i] "k: v"... FILE` | Add keys; an existing key is left alone. Creates the block if none. |
| `smatter set [-i] "k: v"... FILE` | As `add`, but an existing key is replaced in place. |
| `smatter rm [-i] KEY... FILE` | Remove keys. A missing key is not an error. |
| `smatter get KEY FILE` | The value of one key. Exit 2 and no output if missing. |
| `smatter split FILE` | The block to stderr, the rest of the script to stdout. |

Every command that reads a block validates it first and exits 1 with the errors on stderr. A change that would make an invalid block is refused and nothing is written. Usage errors exit 64.

## Examples

Each example was run; the output is real. `job.sh` starts as:

```sh
#!/bin/sh
#SBATCH -c 4
echo go
```

`fm.yml` holds `title: nightly` and `hosts: node01`.

**inject**: add a block. The file is not changed without `-i`.

```console
$ smatter inject fm.yml job.sh
#!/bin/sh
#SBATCH -c 4
#---
#title: nightly
#hosts: node01
#---
echo go
$ smatter inject -i fm.yml job.sh        # now the file has the block
$ smatter inject fm.yml job.sh
job.sh:3: file already has a front matter block     # exit 1
```

**inject -f**: replace the block. `fm2.yml` holds `title: weekly`.

```console
$ smatter inject -f fm2.yml job.sh
#!/bin/sh
#SBATCH -c 4
#---
#title: weekly
#---
echo go
```

**clear**: remove the block.

```console
$ smatter clear job.sh
#!/bin/sh
#SBATCH -c 4
echo go
```

**extract**, **get**, **validate**:

```console
$ smatter extract job.sh
title: nightly
hosts: node01
$ smatter get title job.sh
nightly
$ smatter get nope job.sh; echo $?
2
$ smatter validate job.sh; echo $?
0
```

**add**, **set**, **rm** (shown without `-i`; output trimmed to the block):

```console
$ smatter add "class: change" job.sh
...
#title: nightly
#hosts: node01
#class: change
#---
$ smatter set "title: hourly" job.sh
...
#title: hourly
#hosts: node01
$ smatter rm hosts job.sh
...
#title: nightly
#---
```

**split**: the block goes to stderr, the script to stdout.

```console
$ smatter split job.sh 2>block.txt
#!/bin/sh
#SBATCH -c 4
echo go
$ cat block.txt
---
title: nightly
hosts: node01
---
```

An invalid block:

```console
$ smatter validate bad.sh; echo $?
bad.sh:3: bad line in block (want '#key: value', '# text' or '#')
1
```

## Tests

`bats tests/`. The golden cases in `tests/cases/` are pairs `NAME.sh` and `NAME.expect`. `.expect` holds the `validate` output (run from inside `tests/cases/`, so file names are bare) and a last line `exit: N`. The `.expect` files were produced by this tool and read by hand once; a second parser must match them.

## Choices

Where the spec was silent, the simplest reading:

- A CR is a byte like any other: a CRLF file is refused (the opening `#---\r` is not exact). Lines this tool writes end in LF; lines it does not touch keep their bytes.
- `#key:` (empty value) and `#key:value` (no space) are errors. The value is everything after the first `: `, so `#title: a: b` has value `a: b`.
- A blank line inside the block is an error (it is not `#`).
- Closing `#---` must be exact: `#--- ` with trailing text is a bad line, and the block is then unclosed.
- Any exact `#---` line outside the one valid block is an error (a `#---x` line after the closing line is not): "second front matter block" if a block exists, "front matter after the first command" if the line comes after code.
- NUL, control and non-ASCII bytes, the 512-byte and the 64-line limits apply to lines inside the block only; the body may hold any byte. The 64-line count excludes the two `#---` lines.
- `inject` and a first `add`/`set` skip leading lines that start with `#!` (shebang, sbang) or `#SBATCH`, `#$`, `#PBS`, `#BSUB`, then place the block. They stop at the first other line, blank or not.
- `split` sends both `#---` lines to stderr as `---`, and block lines with the leading `#` removed (a comment keeps its leading space). Neither delimiter appears on stdout. A file with no block goes to stdout unchanged.
- `rm` of the last key leaves an empty block (`#---` twice).
- `extract` drops comment lines. `get` of a key in an invalid file exits 1, not 2.
- A missing final newline is kept by every command.
- A symlink given to `-i` is replaced by a regular file (the `mv` swaps the link); no special handling.
- `validate` prints errors on stdout; every other command prints them on stderr.
