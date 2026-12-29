#!/bin/bash
# Started by ayaneo-2s.desktop: puts AYANEO 2S into the start menu, fetches a newer version of this package and opens the
# window. None of this needs the password, and if it does not work, the window opens with what is there.
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1
REPO=https://github.com/t3mr0i/ayaneo-2s-steamos
menu=$HOME/.local/share/applications/ayaneo-2s.desktop
say() { kdialog --title "AYANEO 2S" --passivepopup "$1" 8 >/dev/null 2>&1 & }

if ! cmp -s ayaneo-2s.desktop "$menu"; then mkdir -p "${menu%/*}" && cp ayaneo-2s.desktop "$menu"; fi

# Only the copy that ayaneo-2s.desktop has loaded is updated. A copy in any other folder is left as it is
if [ "$(pwd -P)" = "$(readlink -f "$HOME/ayaneo-2s-steamos")" ]; then
  from=$([ -d .git ] && git config --get remote.origin.url)
  if [ "${from%.git}" != "$REPO" ]; then
    say "This copy was not loaded from GitHub, so it is not updated."
  elif [ -n "$(git status --porcelain --untracked-files=no 2>&1)" ]; then
    say "Not updated, because files in the folder ayaneo-2s-steamos were changed."
  else
    export GIT_TERMINAL_PROMPT=0 GIT_ASKPASS=true
    timeout 20 git pull -q --ff-only 2>/dev/null |
      zenity --progress --pulsate --auto-close --no-cancel --width=420 --title="AYANEO 2S" --text="Looking for a newer version ..." 2>/dev/null
    [ "${PIPESTATUS[0]}" = 0 ] || say "Could not look for a newer version. Opening the one that is here."
  fi
fi
exec bash src/start.sh
