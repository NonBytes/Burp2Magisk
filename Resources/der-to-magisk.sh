#!/bin/bash
set -euo pipefail
export LC_ALL=C
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
(($# == 2 || $# == 3)) || {
  echo 'Expected an output directory, one certificate, and an optional project name' >&2
  exit 1
}
base=$(cd -- "$(dirname -- "$0")" && pwd)
out=$1
input=$2
# Strip control characters (including newlines) up front so no later
# line-based tool (sed, tr) ever sees an embedded newline to split on.
project=$(printf '%s' "${3:-}" | tr -d '\000-\037\177')
[[ ! -e "$out" && ! -L "$out" ]] || { echo 'Output already exists' >&2; exit 1; }
tmp=$(mktemp -d "${TMPDIR:-/tmp}/b2m.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

module="$tmp/module"
mkdir "$module"
mkdir -p "$module/system/etc/security/cacerts"

/bin/bash "$base/burp-ca-to-android.sh" -o "$tmp/converted" -- "$input"
certs=("$tmp/converted/"*.0)
[[ ${#certs[@]} = 1 && -f ${certs[0]} ]]
name=${certs[0]##*/}
hash=${name%.0}
cp "${certs[0]}" "$module/system/etc/security/cacerts/$name"

# Derive a filesystem-safe id component from free-form project text: lowercase,
# non-alphanumeric runs collapsed to one underscore, trimmed, length-capped.
# A project that sanitizes away to nothing (e.g. only emoji) is treated as none.
project_slug=$(
  printf '%s' "$project" | tr '[:upper:]' '[:lower:]' \
    | sed -E 's/[^a-z0-9]+/_/g; s/^_+//; s/_+$//'
)
project_slug=${project_slug:0:24}
# Control characters were already stripped above; just cap the display length.
project_display=${project:0:60}

if [[ -n "$project_slug" ]]; then
  module_id="burp_ca_${project_slug}_${hash}"
  module_name="Burp CA - $project_display ($hash)"
else
  module_id="burp_ca_$hash"
  module_name="Burp CA ($hash)"
fi

for name in post-fs-data.sh mount-ca.sh; do
  cp "$base/ModuleTemplate/$name" "$module/$name"
done
cp "$base/ModuleTemplate/LICENSE" "$module/LICENSE"
# printf, not a heredoc, so project text is data and can never be interpreted
# as shell syntax (command substitution, etc).
{
  printf 'id=%s\n' "$module_id"
  printf 'name=%s\n' "$module_name"
  printf 'version=1.0\n'
  printf 'versionCode=1\n'
  printf 'author=Burp2Magisk\n'
  printf 'description=Burp2Magisk custom CA module for Android system and Conscrypt trust stores.\n'
} > "$module/module.prop"
cat > "$module/customize.sh" <<'CUSTOMIZE'
ui_print "Installing supplied CA certificate(s)"
for cert in "$MODPATH"/system/etc/security/cacerts/*.0; do
  name=${cert##*/}
  for store in /system/etc/security/cacerts /apex/com.android.conscrypt/cacerts; do
    if [ -f "$store/$name" ] && ! cmp -s "$cert" "$store/$name"; then
      abort "CA filename collision: $store/$name"
    fi
  done
done
set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/post-fs-data.sh" 0 0 0755
set_perm "$MODPATH/mount-ca.sh" 0 0 0755
CUSTOMIZE
chmod 0755 "$module/post-fs-data.sh" "$module/mount-ca.sh"
chmod 0644 "$module/module.prop" "$module/customize.sh" "$module"/system/etc/security/cacerts/*.0
(cd "$module" && /usr/bin/zip -q -r "$tmp/BurpCA-Magisk.zip" .)
/usr/bin/unzip -tq "$tmp/BurpCA-Magisk.zip" >/dev/null
mkdir "$out"
cp "$tmp/BurpCA-Magisk.zip" "$out/"
echo 'ZIP created successfully.'
