# Embedded in each backup run; target_home is written by the installer.
# shellcheck disable=SC2154
set -eu
set -o pipefail
umask 077
backup_run=$(cd "$(dirname "$0")" && pwd -P)
pending_file=''
trap 'if [ -n "$pending_file" ]; then rm -f "$pending_file"; fi' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP
fail() { printf 'Restore error: %s\n' "$*" >&2; exit 1; }

# Shell startup files are machine-local, so their payload was merged into a
# block between these exact lines. install.sh and scripts/build.sh repeat them.
block_begin_marker='# ---- dotfiles: begin managed block ----'
block_end_marker='# ---- dotfiles: end managed block ----'

# Locate the block in a file: 0 sets block_begin and block_end to its line
# numbers, 1 means no markers, 2 means repeated, unpaired or reversed markers.
find_block() {
  local line number=0 begins=0 ends=0
  block_begin=0; block_end=0
  while IFS= read -r line || [ -n "$line" ]; do
    number=$((number + 1))
    case "$line" in
      "$block_begin_marker") begins=$((begins + 1)); block_begin=$number ;;
      "$block_end_marker") ends=$((ends + 1)); block_end=$number ;;
    esac
  done < "$1"
  if [ "$begins" -eq 0 ] && [ "$ends" -eq 0 ]; then return 1; fi
  [ "$begins" -eq 1 ] && [ "$ends" -eq 1 ] && [ "$block_begin" -lt "$block_end" ] || return 2
}
block_text() { head -n "$3" "$1" | tail -n "+$2"; }

# Choose how the current entry can be undone: none; file, the exact original
# bytes; block, only the marked block of a startup file edited since; changed.
assess() {
  local status=0 current
  action=none
  if [ "$had_original" = yes ] && cmp -s "$target" "$backup_run/originals/$id"; then return 0; fi
  if [ "$had_original" = no ] && [ ! -e "$target" ]; then return 0; fi
  action='file'
  if cmp -s "$target" "$backup_run/installed/$id"; then return 0; fi
  action=changed
  if [ "$mode" != block ] || [ ! -f "$target" ]; then return 0; fi
  find_block "$target" || status=$?
  # A block already removed by hand leaves nothing to undo.
  if [ "$status" -eq 1 ]; then action=none; fi
  [ "$status" -eq 0 ] || return 0
  current=$(block_text "$target" "$block_begin" "$block_end")
  find_block "$backup_run/installed/$id" || return 0
  if [ "$current" = "$(block_text "$backup_run/installed/$id" "$block_begin" "$block_end")" ]; then
    action=block
  fi
}
safe_destination() {
  local relative=$1 current=$target_home part
  while [ -n "$relative" ]; do
    part=${relative%%/*}
    if [ "$relative" = "$part" ]; then relative=''; else relative=${relative#*/}; fi
    current="$current/$part"
    [ ! -L "$current" ] || return 1
    if [ -n "$relative" ]; then
      [ ! -e "$current" ] || [ -d "$current" ] || return 1
    else
      [ ! -e "$current" ] || [ -f "$current" ] || return 1
    fi
  done
}
if ! { exec 3<>/dev/tty; } 2>/dev/null; then fail 'An interactive terminal is required.'; fi
[ -d "$target_home" ] && [ ! -L "$target_home" ] || fail 'Original home directory is unavailable or has become a symlink.'

# Assess all paths before changing any. A later local edit stops restoration.
count=0
while IFS=$'\t' read -r id destination had_original mode; do
  [ -f "$backup_run/completed/$id" ] && [ ! -f "$backup_run/restored/$id" ] || continue
  safe_destination "$destination" || fail "Unsafe destination: $destination"
  target="$target_home/$destination"
  assess
  case "$action" in
    none) continue ;;
    file) printf 'Restore ~/%s\n' "$destination" ;;
    block) printf 'Restore ~/%s (marked block only; other edits since installation stay)\n' "$destination" ;;
    *) fail "$destination changed since installation. Preserve or reconcile your edits before restoring." ;;
  esac
  count=$((count + 1))
done < "$backup_run/manifest.tsv"
if [ "$count" -eq 0 ]; then printf 'Nothing to restore.\n'; exit 0; fi
printf 'Restore %s file(s)? [y/N]: ' "$count" >&3
IFS= read -r answer <&3 || exit 0
case "$answer" in y|Y|yes|YES) ;; *) printf 'Cancelled.\n'; exit 0 ;; esac

while IFS=$'\t' read -r id destination had_original mode; do
  [ -f "$backup_run/completed/$id" ] && [ ! -f "$backup_run/restored/$id" ] || continue
  safe_destination "$destination" || fail "Unsafe destination: $destination"
  target="$target_home/$destination"
  assess
  case "$action" in none) continue ;; file|block) ;; *) fail "$destination changed during review." ;; esac
  if [ "$action" = block ]; then
    find_block "$target" || fail "$destination changed during review."
    begin=$block_begin; end=$block_end
    pending_file=$(mktemp "$(dirname "$target")/.dotfiles-restore.XXXXXX")
    cp -p "$target" "$pending_file"
    {
      if [ "$begin" -gt 1 ]; then head -n "$((begin - 1))" "$target"; fi
      # Put back the block this installation replaced, if there was one.
      if [ "$had_original" = yes ] && find_block "$backup_run/originals/$id"; then
        block_text "$backup_run/originals/$id" "$block_begin" "$block_end"
      fi
      tail -n "+$((end + 1))" "$target"
    } > "$pending_file"
    mv -f "$pending_file" "$target"
    pending_file=''
  elif [ "$had_original" = yes ]; then
    pending_file=$(mktemp "$(dirname "$target")/.dotfiles-restore.XXXXXX")
    cp -p "$backup_run/originals/$id" "$pending_file"
    mv -f "$pending_file" "$target"
    pending_file=''
  else
    # Move newly installed files into the backup instead of deleting them.
    mv "$target" "$backup_run/removed/$id"
  fi
  touch "$backup_run/restored/$id"
  printf 'Restored ~/%s\n' "$destination"
done < "$backup_run/manifest.tsv"
printf 'Restoration complete. Backups remain at %s\n' "$backup_run"
