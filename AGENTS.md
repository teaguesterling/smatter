# smatter for agents

Use `smatter` to read or write the front matter block of a shell script. Do not edit the block by hand.

## When to use front matter

- The script needs metadata that a tool reads: a title, hosts, a class.
- A tool must read that metadata without running the script.
- Do not add a block for data that only the script uses.

## Grammar in five lines

1. The block opens and closes with a line that is exactly `#---`. It opens in the first 20 lines.
2. Inside, each line is `#key: value`, `# any text`, or `#` alone.
3. A key is `[a-z][a-z0-9_-]{0,31}`. The value is not empty. Each key appears once.
4. Inside the block, bytes are 0x20 to 0x7e only. No CR, tab or NUL.
5. The file is at most 64 KiB. One block only. The body after the block may hold anything. Some callers (for example a deploy tool's action files) also require every byte outside the block to be printable ASCII, newline or tab; check the caller's rules.

## Commands

| Need | Command |
|---|---|
| Add a block | `smatter inject [-i] FM.yml FILE` |
| Replace a block | `smatter inject -i -f FM.yml FILE` |
| Remove a block | `smatter clear [-i] FILE` |
| Read all keys | `smatter extract FILE` |
| Read one key | `smatter get KEY FILE` |
| Add, change, remove keys | `smatter add\|set "k: v"... FILE`, `smatter rm KEY... FILE` (each takes `-i`) |
| Check a file | `smatter validate FILE` |
| Block and body apart | `smatter split FILE` (block on stderr, body on stdout) |

Without `-i`, a command that changes a file writes the result to stdout and leaves the file as it is.
With `-i`, it edits the file in place and keeps the mode.

## Exit codes

| Code | Meaning |
|---|---|
| 0 | Success. `clear` of a file with no block is also 0. |
| 1 | Invalid block, or the change would make one. Nothing is written. |
| 2 | `get`: the key is missing. |
| 64 | Usage error. |

## Rules

- Never parse the block with `sed` or `awk`. Use `smatter get` or `smatter split`.
- Run `smatter validate FILE` after any edit that did not go through smatter.
- A file with a NUL byte is valid, but smatter refuses to rewrite it (exit 1).
