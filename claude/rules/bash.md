---
paths:
  - "**/*.sh"
  - "**/*.bash"
---

# Bash style

Overrides CLAUDE.md for Bash.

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
