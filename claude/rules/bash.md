---
paths:
  - "**/*.sh"
  - "**/*.bash"
---

# Bash style

Overrides CLAUDE.md for Bash.

## Docstrings

- Every function body opens with a one-line comment saying what it does, plus one line per argument the body doesn't name (`local host="$1"` names it). Mention the output or return status only if name/code don't make it obvious.

  ```bash
  certinfo() {
      # Print the validity dates of a host's TLS certificate
      #   $1: hostname to connect to on port 443
  ```

- If every function in a file takes the same argument, describe it once in the file's header comment.

## Settings

- Space before a redirection operator, none between it and its target:

  ```bash
  echo "hi" >hello.txt
  myprogram <infile
  cat <<EOF >outfile
  : >emptied_file
  ```

- Use Bash's `[[ ]]` for tests, not POSIX `[ ]`

- A variable inside a larger string uses `${}`; a plain variable reference can omit the braces:

  ```bash
  echo "${host_dir}/dbdata"
  echo "$host_dir"
  ```
