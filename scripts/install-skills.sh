#!/usr/bin/env bash
# Installs the iOS skill packs used to build FORM into ~/.claude/skills (Claude Code).
set -euo pipefail
dest="${HOME}/.claude/skills"; tmp="$(mktemp -d)"; mkdir -p "$dest"
for repo in rshankras/claude-code-apple-skills dpearson2699/swift-ios-skills komako-workshop/stringers; do
  git clone --depth 1 -q "https://github.com/${repo}" "${tmp}/${repo##*/}"
done
find "$tmp" -name SKILL.md -not -path '*/.git/*' | while read -r f; do
  d="$(dirname "$f")"; name="$(basename "$d")"
  target="${dest}/${name}"; [ -e "$target" ] && target="${dest}/$(basename "$(dirname "$(dirname "$d")")")-${name}"
  rm -rf "$target"; cp -R "$d" "$target"
done
rm -rf "$tmp"; echo "installed $(ls "$dest" | wc -l) skills into $dest"
