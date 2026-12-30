if [ ! -f mako-fg.json ]; then
  echo "run this from the mako-nix root: mako-fg.json is not in $(pwd)" >&2
  exit 1
fi

tags=$(git ls-remote --tags --refs "$URL" 'V[0-9]*')
version=$(sed -n 's|.*refs/tags/V||p' <<<"$tags" | sort -V | tail -n 1)
if [ -z "$version" ]; then
  echo "$URL has no tag of the form V<version>" >&2
  exit 1
fi
if [ "$version" = "$(jq -er .version mako-fg.json)" ]; then
  echo "mako-fg.json already pins MAKO FG $version"
  exit 0
fi

fetched=$(nix-prefetch-git --quiet --fetch-lfs --sparse-checkout "$SPARSE_CHECKOUT" --url "$URL" --rev "refs/tags/V$version")
jq --arg version "$version" '{version: $version, hash: .hash}' <<<"$fetched" >mako-fg.json.new
mv mako-fg.json.new mako-fg.json
echo "mako-fg.json now pins MAKO FG $version"
