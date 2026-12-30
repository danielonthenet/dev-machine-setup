#!/bin/bash
# Collapse per-repo Terraform provider copies into the shared plugin cache.
#
# Each root module's .terraform/providers/<host>/<ns>/<type>/<ver>/<platform> dir is
# moved into $TF_PLUGIN_CACHE_DIR (same layout) and replaced by a symlink. Duplicates
# are verified byte-identical before deletion. No `terraform init` or network needed.
# Safe to re-run: existing symlinks are skipped.
#
# Usage: terraform_cache_dedupe.sh [--run] [root_dir...]   (default root: ~/Workspace; dry run without --run)

RUN=0; [[ "${1:-}" == "--run" ]] && { RUN=1; shift; }
ROOTS=("$@"); [[ ${#ROOTS[@]} -gt 0 ]] || ROOTS=("$HOME/Workspace")
CACHE="${TF_PLUGIN_CACHE_DIR:-$HOME/.terraform.d/plugin-cache}"
[[ "$CACHE" == "$HOME"/?* ]] || { echo "Refusing cache dir outside \$HOME: $CACHE"; exit 1; }

seen=$(mktemp); trap 'rm -f "$seen"' EXIT   # "rel<TAB>first_path" for dry-run and in-run dupes
moved=0; deduped=0; skipped=0; freed_kb=0
[[ $RUN == 1 ]] && mkdir -p "$CACHE"
echo "Terraform provider dedupe -> ${CACHE/#$HOME/~} ($([[ $RUN == 1 ]] && echo RUN || echo "dry run, pass --run"))"

while IFS= read -r -d '' src; do
    rel="${src#*/.terraform/providers/}"
    kb=$(du -sk "$src" | cut -f1)
    canon="$CACHE/$rel"
    first=$(awk -F'\t' -v r="$rel" '$1==r{print $2; exit}' "$seen")
    if [[ -d "$canon" ]]; then ref="$canon"; elif [[ -n "$first" ]]; then ref="$first"; else ref=""; fi

    if [[ -z "$ref" ]]; then                       # first copy becomes the cache entry
        printf '%s\t%s\n' "$rel" "$src" >> "$seen"
        moved=$((moved+1)); echo "  move  $rel  ($((kb/1024))M)"
        if [[ $RUN == 1 ]]; then
            mkdir -p "$(dirname "$canon")" && mv "$src" "$canon" && ln -s "$canon" "$src" || exit 1
        fi
    elif diff -rq "$ref" "$src" >/dev/null 2>&1; then  # identical duplicate
        deduped=$((deduped+1)); freed_kb=$((freed_kb+kb)); echo "  dedup $rel  ($((kb/1024))M)  ${src%/.terraform/*}"
        if [[ $RUN == 1 ]]; then
            rm -rf "$src" && ln -s "$canon" "$src" || exit 1
        fi
    else
        skipped=$((skipped+1)); echo "  SKIP  differs from cache: $src"
    fi
done < <(for r in "${ROOTS[@]}"; do
    find "$r" -type d -name .terraform -prune -print0 2>/dev/null |
        xargs -0 -I{} find {}/providers -mindepth 5 -maxdepth 5 -type d -print0 2>/dev/null
done)

echo "Cache entries added: $moved, duplicates collapsed: $deduped, skipped: $skipped"
awk -v k=$freed_kb -v run=$RUN 'BEGIN{printf "%s %.1f GB from duplicates\n", run ? "Freed" : "Would free", k/1048576}'
