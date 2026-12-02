#!/usr/bin/env bash
# Copy the published Framer home page into site/index.html and deploy it.
# The domain points to GitHub Pages, so a Publish in Framer alone does not change drapala.com.br.
#
# Usage: scripts/sync-from-framer.sh "<phrase that must be on the new page>" [--push]
set -euo pipefail

# Two Framer projects ("Drapala" and "Drapala (copy 2)") publish here. Use the one that has the new copy.
FRAMER_URLS=("https://drapala.framer.website" "https://drapalatech.framer.website")
LIVE_URL="https://drapala.com.br"
phrase="${1:?pass a phrase from the new copy, e.g. the hero title}"
push="${2:-}"

# The page splits text across <span> tags and HTML entities, so a plain grep misses it.
# Text that is not in the first render (carousel slides, closed FAQ answers) lives only in the
# page's .mjs modules, so look there too.
has_phrase() {
  python3 -c '
import html, re, sys, urllib.request
raw = open(sys.argv[1]).read()
want = " ".join(sys.argv[2].split())
s = re.sub(r"<(script|style)[^>]*>.*?</\1>", " ", raw, flags=re.S)
if want in " ".join(html.unescape(re.sub(r"<[^>]+>", "", s)).split()):
    sys.exit(0)
for url in sorted(set(re.findall(r"https://framerusercontent\.com/sites/[^\"]+\.mjs", raw))):
    try:
        js = urllib.request.urlopen(url, timeout=30).read().decode("utf-8", "replace")
    except OSError:
        continue
    if want in " ".join(js.split()):
        sys.exit(0)
sys.exit(1)' "$1" "$2"
}

cd "$(dirname "$0")/.."
tmp="$(mktemp)"
src=""
for url in "${FRAMER_URLS[@]}"; do
  curl -fsSL "$url/" -o "$tmp" || continue
  if has_phrase "$tmp" "$phrase"; then src="$url"; break; fi
done

if [ -z "$src" ]; then
  echo "No Framer site contains: $phrase" >&2
  echo "Checked: ${FRAMER_URLS[*]}. Publish in Framer first, or check the phrase." >&2
  exit 1
fi
echo "Source: $src"

# Canonical and og:url must name the real domain.
sed -e "s#$src#$LIVE_URL#g" "$tmp" > site/index.html
rm -f "$tmp"

git --no-pager diff --stat -- site/index.html
[ "$push" = "--push" ] || { echo "Dry run. Add --push to commit and deploy."; exit 0; }

git add site/index.html scripts/sync-from-framer.sh
git commit -q -m "Update the home page from the published Framer site"
git push -q origin main

# The live check compares bytes with the committed file. A phrase check passes too early when
# the phrase was already on the old page.
echo "Waiting for $LIVE_URL to serve the new page..."
for _ in $(seq 1 40); do
  curl -fsSL "$LIVE_URL/?nocache=$RANDOM" -o "$tmp.live" || true
  if cmp -s "$tmp.live" site/index.html; then
    echo "Live: $LIVE_URL serves the committed page."
    exit 0
  fi
  sleep 15
done
echo "Not live after 10 min. Check the Actions tab of drapala/drapala-com-br." >&2
exit 1
