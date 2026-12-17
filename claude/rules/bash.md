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
