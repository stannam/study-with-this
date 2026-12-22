#!/usr/bin/env bash
set -euo pipefail

BIN="${1:?binary path required}"
FW_DIR="${2:?frameworks dir required}"

mkdir -p "$FW_DIR"

# Copy a dylib into Frameworks if it is a Homebrew path and not already present
copy_if_needed() {
  local dep="$1"
  # Skip system libs
  if [[ "$dep" == /usr/lib/* || "$dep" == /System/* ]]; then
    return 0
  fi

  # Only bundle "absolute" deps (Homebrew, etc.)
  if [[ "$dep" != /* ]]; then
    return 0
  fi

  local base
  base="$(basename "$dep")"

  if [[ ! -f "$FW_DIR/$base" ]]; then
    echo "Copying: $dep -> $FW_DIR/$base"
    cp "$dep" "$FW_DIR/$base"
    chmod 644 "$FW_DIR/$base"
  fi
}

# List deps from otool -L (first column lines that start with / or @)
list_deps() {
  otool -L "$1" | tail -n +2 | awk '{print $1}'
}

# Rewrite references in a Mach-O file: /opt/homebrew/.../libX.dylib -> @rpath/libX.dylib
rewrite_links() {
  local file="$1"
  while IFS= read -r dep; do
    if [[ "$dep" == /opt/homebrew/* || "$dep" == /usr/local/* ]]; then
      local base
      base="$(basename "$dep")"
      install_name_tool -change "$dep" "@rpath/$base" "$file"
    fi
  done < <(list_deps "$file")
}

# Set the dylib "id" to @rpath/<name> so others can link to it inside the bundle
set_dylib_id() {
  local dylib="$1"
  local base
  base="$(basename "$dylib")"
  install_name_tool -id "@rpath/$base" "$dylib"
}

# --- Step 1: Copy transitive deps recursively ---
queue=("$BIN")

seen=()
already_seen() {
  local x="$1"
  for s in "${seen[@]}"; do
    [[ "$s" == "$x" ]] && return 0
  done
  return 1
}

while [[ ${#queue[@]} -gt 0 ]]; do
  cur="${queue[0]}"
  queue=("${queue[@]:1}")

  while IFS= read -r dep; do
    # If the dep is already in Frameworks (we'll refer to it by @rpath later), skip copying.
    if [[ "$dep" == @rpath/* ]]; then
      continue
    fi

    # Copy into Frameworks if needed
    copy_if_needed "$dep"

    # If we copied it (or it already exists), scan that copy for more deps
    if [[ "$dep" == /opt/homebrew/* || "$dep" == /usr/local/* ]]; then
      base="$(basename "$dep")"
      local_copy="$FW_DIR/$base"
      if [[ -f "$local_copy" ]]; then
        if ! already_seen "$local_copy"; then
          seen+=("$local_copy")
          queue+=("$local_copy")
        fi
      fi
    fi
  done < <(list_deps "$cur")
done

# --- Step 2: Rewrite the binary to use @rpath ---
echo "Rewriting binary load commands..."
rewrite_links "$BIN"

# --- Step 3: Fix each bundled dylib: set id + rewrite its own deps to @rpath ---
echo "Fixing bundled dylibs..."
for dylib in "$FW_DIR"/*.dylib; do
  [[ -e "$dylib" ]] || continue
  set_dylib_id "$dylib"
  rewrite_links "$dylib"
done

# Optional: show final deps
echo "== Final deps for binary =="
otool -L "$BIN"
