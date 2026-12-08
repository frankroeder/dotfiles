#!/usr/bin/env bash
# Tests for asahi-archive (Thunar's Extract here / Compress to .zip) on scratch files: real bsdtar / zip, fake notify-send
# (-p prints id 7; -w lives until $tmp/dismissed or $tmp/cancel exists, the latter = a click on Cancel) and gdbus (the
# bar's updates). SLOW=<s> delays bsdtar: a job long enough for the progress bar.

set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fails=0
pass() { echo "ok  $1"; }
fail_at() { echo "FAIL $1"; fails=$((fails + 1)); }

mkdir -p "$tmp/bin" "$tmp/w"
cat >"$tmp/bin/notify-send" <<EOF
#!/bin/bash
echo "\$*" >>"$tmp/notify.log"
case " \$* " in *" -p "*) echo 7 ;; esac
case " \$* " in *" -w "*)
  while [ ! -e "$tmp/dismissed" ] && [ ! -e "$tmp/cancel" ]; do sleep 0.1; done
  [ -e "$tmp/cancel" ] && echo cancel ;;
esac
EOF
# gdbus call --session --dest … --object-path … --method <method> <args…>: logs "gdbus <method> <args…>"
printf '#!/bin/bash\necho "gdbus ${*:8}" >>"%s/notify.log"\necho "(uint32 7,)"\n' "$tmp" >"$tmp/bin/gdbus"
printf '#!/bin/bash\nsleep "${SLOW:-0}"\nexec /usr/bin/bsdtar "$@"\n' >"$tmp/bin/bsdtar"
chmod +x "$tmp/bin"/*
ar() { PATH="$tmp/bin:$PATH" "$here/asahi-archive" "$@"; }

cd "$tmp/w"
mkdir -p "my folder/sub" proj
echo a >"my folder/a.txt"; echo b >"my folder/sub/b.txt"; echo p >proj/p.txt; echo 1 >one.txt; echo 2 >two.txt
zip -qr proj.zip proj
zip -q mixed.zip one.txt two.txt
tar czf res.tar.gz "my folder"
echo "not an archive" >broken.zip
rm -r proj

# --- extract ---
ar extract "$tmp/w/mixed.zip"
if [ "$(cat mixed/one.txt mixed/two.txt)" = "1"$'\n'"2" ]; then
  pass "several entries → a folder named after the archive"
else
  fail_at "mixed: $(ls -R mixed 2>&1)"
fi
ar extract "$tmp/w/proj.zip"
if [ "$(cat proj/p.txt)" = p ] && [ ! -e proj/proj ]; then
  pass "a zipped folder → that folder, not a folder in a folder"
else
  fail_at "proj: $(ls -R proj 2>&1)"
fi
ar extract "$tmp/w/proj.zip"
if [ "$(cat "proj 2/p.txt")" = p ] && [ "$(cat proj/p.txt)" = p ]; then
  pass "again → \"proj 2\", the first one untouched"
else
  fail_at "proj 2: $(ls 2>&1)"
fi
mv "my folder" kept
ar extract "$tmp/w/res.tar.gz"
if [ "$(cat "my folder/sub/b.txt")" = b ] && [ ! -e res ] && [ ! -e res.tar ]; then
  pass ".tar.gz holding one folder → that folder under its own name (a space in it)"
else
  fail_at "res.tar.gz: $(ls 2>&1)"
fi
: >"$tmp/notify.log"
ar extract "$tmp/w/broken.zip" "$tmp/w/mixed.zip"
if [ ! -e broken ] && [ "$(grep -c 'Could not extract broken.zip' "$tmp/notify.log")" = 1 ] && [ -f "mixed 2/one.txt" ]; then
  pass "a broken archive: nothing left behind, one notification, the next archive still extracts"
else
  fail_at "broken: $(ls 2>&1) / $(cat "$tmp/notify.log")"
fi

# --- compress ---
ar compress "$tmp/w/my folder"
if [ "$(bsdtar -tf "my folder.zip" | sort | tr '\n' ' ')" = "my folder/ my folder/a.txt my folder/sub/ my folder/sub/b.txt " ]; then
  pass "a folder → \"<name>.zip\" beside it, paths relative"
else
  fail_at "compress folder: $(ls 2>&1) / $(bsdtar -tf "my folder.zip" 2>&1)"
fi
before="$(stat -c '%s %Y' "my folder.zip")"
ar compress "$tmp/w/my folder"
if [ -f "my folder 2.zip" ] && [ "$(stat -c '%s %Y' "my folder.zip")" = "$before" ]; then
  pass "again → \"<name> 2.zip\", the first zip untouched"
else
  fail_at "compress twice: $(ls 2>&1)"
fi
ar compress "$tmp/w/one.txt" "$tmp/w/two.txt" "$tmp/w/kept"
if [ "$(bsdtar -tf one.txt.zip | sort | tr '\n' ' ')" = "kept/ kept/a.txt kept/sub/ kept/sub/b.txt one.txt two.txt " ]; then
  pass "a selection → \"<first name>.zip\" with every item"
else
  fail_at "compress selection: $(bsdtar -tf one.txt.zip 2>&1)"
fi
# Thunar's search results / Recent: items from several folders, named from the folder they share.
ar compress "$tmp/w/one.txt" "$tmp/w/kept/sub/b.txt"
if [ "$(bsdtar -tf "one.txt 2.zip" | sort | tr '\n' ' ')" = "kept/sub/b.txt one.txt " ]; then
  pass "items from two folders → paths from the folder they share"
else
  fail_at "compress two folders: $(bsdtar -tf "one.txt 2.zip" 2>&1)"
fi
# Thunar's folder background: the path is the folder itself and the command starts inside it.
(cd "$tmp/w/kept" && ar compress "$tmp/w/kept")
if [ "$(bsdtar -tf kept.zip | sort | tr '\n' ' ')" = "kept/ kept/a.txt kept/sub/ kept/sub/b.txt " ]; then
  pass "started inside the folder (folder background) → the zip lands beside the folder"
else
  fail_at "compress from inside: $(ls "$tmp/w" "$tmp/w/kept" 2>&1)"
fi
ln -s a.txt kept/link
ar compress "$tmp/w/kept"
mkdir x && bsdtar -xf "kept 2.zip" -C x
if [ -L x/kept/link ]; then pass "a symlink stays a link"; else fail_at "symlink: $(ls -la x/kept 2>&1)"; fi

if [ "$(wc -l <"$tmp/notify.log")" = 1 ]; then pass "quick jobs show no notification"; else fail_at "quick: $(cat "$tmp/notify.log")"; fi

# An encrypted zip: left alone, bsdtar asks for the passphrase on the terminal (here: the one this test runs in).
zip -q -P secret locked.zip one.txt
: >"$tmp/notify.log"
ar extract "$tmp/w/locked.zip"
if [ "$(cat "$tmp/notify.log")" = "-a Thunar -i dialog-error Could not extract locked.zip Password-protected archives are not supported" ] \
  && [ ! -e locked ]; then
  pass "an encrypted zip: no passphrase prompt, one notification with the reason, nothing left behind"
else
  fail_at "encrypted: $(ls 2>&1) / $(cut -c1-300 "$tmp/notify.log")"
fi

# --- progress: a job longer than a second gets one notification with a bar, replaced in place, then its result ---
: >"$tmp/notify.log"
SLOW=2.3 ar extract "$tmp/w/mixed.zip"
update="gdbus org.freedesktop.Notifications.Notify Thunar 7  Extracting mixed.zip  \['cancel', 'Cancel'\] {'value': <[0-9]*>, 'transient': <true>}"
if [ "$(sed -n 1p "$tmp/notify.log" | grep -c -- '-e -p -w -A cancel=Cancel -h int:value:[0-9]* Extracting mixed.zip')" = 1 ] \
  && grep -q -- "$update" "$tmp/notify.log" \
  && [ "$(tail -n 1 "$tmp/notify.log")" = "-a Thunar -e -r 7 Extracted mixed.zip → mixed 3" ]; then
  pass "a long extract: a bar with a Cancel button, updated in place, then the result in its place"
else
  fail_at "progress: $(cat "$tmp/notify.log")"
fi
: >"$tmp/notify.log"
(sleep 1.5; touch "$tmp/dismissed") &
SLOW=2.3 ar extract "$tmp/w/mixed.zip"
wait
if ! grep -q '^gdbus' "$tmp/notify.log" && [ "$(wc -l <"$tmp/notify.log")" = 2 ]; then
  pass "bar dismissed: no more bars, the result still comes"
else
  fail_at "dismissed: $(cat "$tmp/notify.log")"
fi
rm "$tmp/dismissed"
: >"$tmp/notify.log"
SLOW=1.3 ar extract "$tmp/w/broken.zip"
if [ "$(tail -n 2 "$tmp/notify.log" | sed -n 1p)" = "gdbus org.freedesktop.Notifications.CloseNotification 7" ] \
  && [ "$(tail -n 1 "$tmp/notify.log" | grep -c -- '-a Thunar -i dialog-error Could not extract broken.zip')" = 1 ] && [ ! -e broken ]; then
  pass "a long extract that fails: the bar leaves, the error is its own notification"
else
  fail_at "slow failure: $(cat "$tmp/notify.log")"
fi
# Cancel after 1.5 s of a 4 s job, two archives selected: the job dies at once, nothing of it stays, the second is not begun.
: >"$tmp/notify.log"
(sleep 1.5; touch "$tmp/cancel") &
SECONDS=0
SLOW=4 ar extract "$tmp/w/mixed.zip" "$tmp/w/proj.zip"
took=$SECONDS
wait
if (( took < 3 )) && [ ! -e "mixed 5" ] && [ ! -e "proj 3" ] && ! grep -q 'Extracted\|Could not' "$tmp/notify.log"; then
  pass "Cancel: the extract stops, its folder is gone, the next archive is not started, no error"
else
  fail_at "cancel: ${took}s / $(ls) / $(cat "$tmp/notify.log")"
fi
rm "$tmp/cancel"
# Cancel clicked during a bar update (a slow gdbus call): notify-send prints "cancel" and ends meanwhile, bash reaps it
# and closes BAR[0]. The click still counts.
printf '#!/bin/bash\necho "gdbus ${*:8}" >>"%s/notify.log"\ntouch "%s/cancel"\nsleep 0.5\necho "(uint32 7,)"\n' "$tmp" "$tmp" >"$tmp/bin/gdbus"
: >"$tmp/notify.log"
SECONDS=0
SLOW=4 ar extract "$tmp/w/mixed.zip"
took=$SECONDS
if (( took < 4 )) && [ ! -e "mixed 5" ] && ! grep -q 'Extracted\|Could not' "$tmp/notify.log"; then
  pass "Cancel during a bar update still stops the job"
else
  fail_at "cancel during gdbus: ${took}s / $(ls) / $(cat "$tmp/notify.log")"
fi
rm "$tmp/cancel"

# --- the menu entries: Thunar puts every field code in shell quotes itself ---
uca="$here/../Thunar/uca.xml"
if grep -qE "[\"'][^<\"' ]*%[fFdDnNuU]" "$uca"; then
  fail_at "uca.xml: a quoted field code (\"%n.zip\" names the file 'name'.zip): $(grep -nE "[\"'][^<\"' ]*%[fFdDnNuU]" "$uca")"
else
  pass "uca.xml: no field code inside quotes"
fi
for verb in extract compress; do
  if grep -qF "asahi/bin/asahi-archive $verb %F</command>" "$uca"; then pass "uca.xml runs asahi-archive $verb"
  else fail_at "uca.xml: no $verb entry"; fi
done

# LibreOffice "Convert to PDF" with a fake flatpak (soffice writes <outdir>/<stem>.pdf and replaces one that is there).
cat >"$tmp/bin/flatpak" <<'EOF'
#!/bin/bash
dir=$7; shift 7
for f in "$@"; do b=${f##*/}; echo "pdf of $b" >"$dir/${b%.*}.pdf"; done
EOF
chmod +x "$tmp/bin/flatpak"
mkdir -p "$tmp/w/docs" "$tmp/w/other"
echo signed >"$tmp/w/docs/contract.pdf"
touch "$tmp/w/docs/contract.docx" "$tmp/w/docs/a.docx" "$tmp/w/docs/a.odt" "$tmp/w/other/b.rtf"
cmd="$(grep -F org.libreoffice.LibreOffice "$uca" | sed 's/.*<command>//; s/<\/command>.*//')"
cmd="${cmd//%F/"'$tmp/w/docs/contract.docx' '$tmp/w/docs/a.docx' '$tmp/w/docs/a.odt' '$tmp/w/other/b.rtf'"}"
(cd "$tmp/w/docs" && PATH="$tmp/bin:$PATH" sh -c "${cmd//%%/%}") || true
if [ "$(cat "$tmp/w/docs/contract.pdf")" = signed ] && [ "$(cat "$tmp/w/docs/contract 2.pdf")" = "pdf of contract.docx" ] \
  && [ "$(cat "$tmp/w/docs/a.pdf" "$tmp/w/docs/a 2.pdf")" = "pdf of a.docx"$'\n'"pdf of a.odt" ] \
  && [ "$(cat "$tmp/w/other/b.pdf")" = "pdf of b.rtf" ] && [ -z "$(ls -A "$tmp/w/docs" "$tmp/w/other" | grep '^\.pdf')" ]; then
  pass "LibreOffice to PDF: a taken name gets \" 2\" (a.docx + a.odt both kept), each PDF beside its own file, no temp dir left"
else
  fail_at "LibreOffice to PDF: $(ls -A "$tmp/w/docs" "$tmp/w/other")"
fi

if (( fails )); then echo "$fails failed"; exit 1; fi
echo "all passed"
