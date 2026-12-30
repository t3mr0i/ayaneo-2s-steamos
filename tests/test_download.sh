#!/bin/bash
# The file people download: runs the Exec line of ayaneo-2s.desktop the way a desktop does, in an empty home folder, with a
# folder on this computer in place of GitHub. The window itself (src/start.sh) is replaced by one line in a file.
cd "$(dirname "$0")/.." || exit 1
W=$(mktemp -d) && W=$(cd "$W" && pwd -P) || exit 1; trap 'rm -rf "$W"' EXIT
URL=https://github.com/t3mr0i/ayaneo-2s-steamos
GIT=$(command -v git); bad=0; count=0
mkdir -p "$W/bin" "$W/hub/src"

cat >"$W/bin/git" <<END
#!/bin/bash
echo "\$*" >>"$W/git.log"
[ -e "$W/offline" ] && case " \$* " in *" clone "* | *" pull "*) echo "fatal: unable to access: Could not resolve host" >&2; exit 128 ;; esac
exec "$GIT" -c protocol.file.allow=always -c "url.file://$W/hub.insteadOf=$URL" "\$@"
END
printf '#!/bin/bash\necho "$*" >>"%s/said"\n' "$W" >"$W/bin/kdialog"
printf '#!/bin/bash\necho "$*" >>"%s/waiting"\ncat >/dev/null\n' "$W" >"$W/bin/zenity"
chmod +x "$W/bin/"*

export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
publish() { # publish VERSION: this is what GitHub has now
  cp ayaneo-2s.desktop "$W/hub/"; cp src/open.sh "$W/hub/src/"
  printf '#!/bin/bash\necho "%s $(pwd -P)" >>"%s/opened"\n' "$1" "$W" >"$W/hub/src/start.sh"
  "$GIT" -C "$W/hub" add -A && "$GIT" -C "$W/hub" commit -qm "$1"
}
"$GIT" init -q -b main "$W/hub" && publish one || exit 1

tap() { # tap FILE: a double-tap. Reads the Exec line as the desktop entry specification says
  rm -f "$W/said" "$W/opened" "$W/waiting" "$W/git.log"
  HOME=$W/home PATH=$W/bin:$PATH python3 - "$1" <<'END'
import re, subprocess, sys
line = next(l[5:].rstrip("\n") for l in open(sys.argv[1], encoding="utf-8") if l.startswith("Exec="))
line = re.sub(r"\\(.)", lambda m: {"s": " ", "n": "\n", "t": "\t", "r": "\r"}.get(m[1], m[1]), line)
words = []
for quoted, plain in re.findall(r'"((?:[^"\\]|\\.)*)"|(\S+)', line):
    if plain:
        assert not re.search(r"""["'\\><~|&;$*?#()`]""", plain), "needs quotes: " + plain
        words.append(sys.argv[1] if plain == "%k" else plain)
    else:
        assert not re.search(r'(?<!\\)(?:\\\\)*[$`]', quoted), "$ or ` without a backslash"
        assert not re.search(r"(?<!%)(?:%%)*%(?!%)", quoted), "single %"
        words.append(re.sub(r'\\(["`$\\])', r"\1", quoted).replace("%%", "%"))
sys.exit(subprocess.run(words, cwd="/").returncode)
END
  rc=$?; sleep 0.2   # messages come from the background
}
has() { grep -qs -- "$2" "$W/$1"; }
ok() { # ok NAME COMMAND...
  local name=$1; shift; count=$((count + 1))
  if "$@"; then echo "ok      $name"; else echo "FAILED  $name"; bad=1; tail -n 5 "$W/said" "$W/opened" "$W/git.log" 2>/dev/null; fi
}
no() { ! "$@"; }
none() { local f; for f; do [ ! -e "$f" ] || return 1; done; }
refused() { none "$W/opened" && [ "$rc" -ne 0 ]; }
new_home() { rm -rf "${W:?}/home" "$W/offline"; mkdir -p "$W/home/Downloads"; cp ayaneo-2s.desktop "$W/home/Downloads/"; }
P=$W/home/ayaneo-2s-steamos; F=$W/home/Downloads/ayaneo-2s.desktop; M=$W/home/.local/share/applications/ayaneo-2s.desktop

new_home; touch "$W/offline"; tap "$F"
ok "first start without a connection: one clear message" has said "connected to the internet"
ok "  exactly one message" [ "$(wc -l <"$W/said")" -eq 1 ]
ok "  no window, nothing left behind" none "$W/opened" "$P" "$W/home/.cache/"ayaneo*

rm "$W/offline"; tap "$F"
ok "first start: opens the window from the home folder" has opened "^one $P\$"
ok "  shows that it is loading" has waiting "Loading from GitHub"
ok "  loads over HTTPS, without the history" has git.log "clone -q --depth 1 $URL "
ok "  is in the start menu" cmp -s ayaneo-2s.desktop "$M"
ok "  says nothing, leaves no temporary files" none "$W/said" "$W/home/.cache/"ayaneo*

publish two; tap "$F"
ok "second start: fetches the newer version first" has opened "^two $P\$"
ok "  shows that it is looking" has waiting "Looking for a newer version"
tap "$M"
ok "start menu: opens the same window" has opened "^two $P\$"
mv "$F" "$F.download"; tap "$F.download"
ok "Firefox calls the file .desktop.download: works too" has opened "^two $P\$"

publish three; touch "$W/offline"; tap "$M"
ok "later without a connection: opens what is there" has opened "^two $P\$"
ok "  and says so" has said "Could not look for a newer version"

rm "$W/offline"; echo "# mine" >>"$P/src/open.sh"; tap "$M"
ok "changed files: not overwritten" grep -q "^# mine" "$P/src/open.sh"
ok "  says why, still opens" has said "files in the folder ayaneo-2s-steamos were changed"
ok "  no download" no has git.log "pull"
ok "  window" has opened "^two $P\$"

new_home; mkdir "$P"; echo hello >"$P/photo"; tap "$F"
ok "foreign folder: untouched" [ "$(ls -A "$P")" = photo ]
ok "  one clear message, no window" has said "already a folder ayaneo-2s-steamos"
ok "  nothing started" refused

new_home; "$GIT" init -q -b main "$P"; "$GIT" -C "$P" remote add origin https://example.com/other; tap "$F"
ok "someone else's git folder: untouched, message" has said "already a folder ayaneo-2s-steamos"
ok "  no download" no has git.log "pull\|clone"
ok "  no window" refused

new_home; W2=$W/hub; "$GIT" -C "$W2" rm -q --cached src/open.sh; "$GIT" -C "$W2" commit -qm "before src/open.sh"
"$GIT" -c protocol.file.allow=always -c "url.file://$W2.insteadOf=$URL" clone -q "$URL" "$P"; publish four; tap "$F"
ok "a copy from before this file existed: updated and opened" has opened "^four $P\$"

new_home; B="$W/home/my games & more/pack \$1"; mkdir -p "$B/src"
cp ayaneo-2s.desktop "$B/"; cp src/open.sh "$W/hub/src/start.sh" "$B/src/"; tap "$B/ayaneo-2s.desktop"
ok "next to the package, special characters in the path: opens that package" grep -qsF "four $B" "$W/opened"
ok "  loads nothing" none "$W/git.log" "$P"
ok "  is in the start menu" [ -e "$M" ]

new_home; mv "$W/home" "$W/my home"; ln -s "$W/my home" "$W/home"; tap "$F"
ok "home folder is a link with a space: loads and opens" has opened "^four $W/my home/ayaneo-2s-steamos\$"
publish five; tap "$F"
ok "  and updates" has opened "^five "

if command -v desktop-file-validate >/dev/null; then ok "desktop-file-validate" desktop-file-validate ayaneo-2s.desktop; fi
echo; [ $bad = 0 ] && echo "all $count checks passed"; exit $bad
