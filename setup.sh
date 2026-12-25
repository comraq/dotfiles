#!/bin/sh

BASEDIR=$(cd "$(dirname "$0")"; pwd -P)

dotfiles="$BASEDIR/files"

# Loops through the dotfiles in the 'files' directory
# - creates sym link for each in '$HOME/'
#
# - backups currently existing '.filename' if it exists and is a regular
#   file
# - backups are stored in the 'backup/' directory
epoch=$(date +%s)

for file in "$dotfiles"/*; do
  filename="${file##*/}"
  if [ -f "$HOME/.$filename" ] && [ ! -L "$HOME/.$filename" ]; then
    if ! cp -f "$HOME/.$filename" "$BASEDIR/backup/.$filename.$epoch"; then
      printf 'Error: failed to back up %s\n' "$HOME/.$filename" >&2
      exit 1
    fi
  fi

  ln -sf "$file" "$HOME/.$filename"
done
