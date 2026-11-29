#!/usr/bin/env bash
# Installs every iOS skill pack used to build FORM into ~/.claude/skills (Claude Code),
# plus the Mobbin plugin. Re-run in any new session or machine.
set -euo pipefail
dest="${HOME}/.claude/skills"; tmp="$(mktemp -d)"; mkdir -p "$dest"

repos=(
  rshankras/claude-code-apple-skills
  dpearson2699/swift-ios-skills
  komako-workshop/stringers
  felipebasurto/unslop-ui
)
# Every skill repo listed in Paul Hudson's index (github.com/twostraws/swift-agent-skills).
git clone --depth 1 -q https://github.com/twostraws/swift-agent-skills "${tmp}/index"
while read -r url; do repos+=("${url#https://github.com/}"); done < <(
  grep -oE 'https://github.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+' "${tmp}/index/README.md" | sort -u)

for repo in "${repos[@]}"; do
  git clone --depth 1 -q "https://github.com/${repo}" "${tmp}/${repo//\//_}" || echo "skip ${repo}"
done

find "$tmp" -name SKILL.md -not -path '*/.git/*' | while read -r f; do
  d="$(dirname "$f")"; [ "$d" = "$tmp" ] && continue
  name="$(basename "$d")"; owner="$(basename "${d#"$tmp"/}" | cut -d_ -f1 | tr '[:upper:]' '[:lower:]')"
  target="${dest}/${name}"; [ -e "$target" ] && target="${dest}/${owner%%/*}-${name}"
  rm -rf "$target"; cp -R "$d" "$target"
done
rm -rf "$tmp"

# ios-animations (hermes-profiles) via the skills CLI
npx -y skills add theheavenlyd3mon/hermes-profiles --skill ios-animations --agent claude-code -y >/dev/null \
  && cp -R .claude/skills/ios-animations "$dest/" 2>/dev/null || true

# Mobbin: 600k real app screens via MCP (needs a Mobbin Pro/Team plan; signs in through the browser)
if command -v claude >/dev/null; then
  claude plugin marketplace add mobbin/skills >/dev/null 2>&1 || true
  claude plugin install mobbin@mobbin >/dev/null 2>&1 || true
fi

echo "installed $(ls "$dest" | wc -l) skills into $dest"
