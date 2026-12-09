!/bin/bash
set -euo pipefail

patches="$(readlink -f -- "${1:?Usage: $0 <patches-dir>}")"
[[ -d "$patches" ]] || { echo "Patches dir not found: $patches" >&2; exit 1; }

shopt -s nullglob

map_project() {
    local p="$1"
    p="${p//_//}"
    p="${p#platform/}"
    case "$p" in
        build)                    p=build/make ;;
        frameworks/proto/logging) p=frameworks/proto_logging ;;
        treble/app)               p=treble_app ;;
        vendor/hardware/overlay)  p=vendor/hardware_overlay ;;
        vendor/partner/gms)       p=vendor/partner_gms ;;
    esac
    printf '%s\n' "$p"
}

reset_repo() {
    git -C "$1" am --abort >/dev/null 2>&1 || true
    git -C "$1" reset --hard -q
    git -C "$1" clean -fdxq
}

for project_path in "$patches"/*; do
    [[ -d "$project_path" ]] || continue
    project="$(basename "$project_path")"
    p="$(map_project "$project")"

    [[ -d "$p" ]] || { echo "Repo not found: $p (from $project)" >&2; exit 1; }
    git -C "$p" rev-parse --is-inside-work-tree >/dev/null 2>&1 \
        || { echo "Not a git repo: $p" >&2; exit 1; }

    echo "==> $p"
    reset_repo "$p"

    applied=0
    for patch in "$project_path"/*.patch; do
        name="$(basename "$patch")"
        echo "  -> $name"

        if am_out="$(git -C "$p" am -3 "$patch" 2>&1)"; then
            applied=$((applied + 1))
            continue
        fi

        printf '%s\n' "$am_out" >&2
        git -C "$p" am --abort >/dev/null 2>&1 || true

        if ! patch -d "$p" -f -p1 --dry-run <"$patch" >/dev/null 2>&1; then
            echo "!! Failed applying $patch to $p" >&2
            exit 1
        fi

        pout="$(patch -d "$p" -f -p1 <"$patch" 2>&1)" || true
        [[ -n "$pout" ]] && printf '%s\n' "$pout" >&2

        if grep -qiE 'reversed|previously applied' <<<"$pout"; then
            echo "!! Patch looks reversed or already applied: $patch" >&2
            exit 1
        fi

        rej="$(find "$p" -name .git -prune -o -name '*.rej' -print -quit)"
        if [[ -n "$rej" ]]; then
            echo "!! Rejected hunks left by $patch: $rej" >&2
            exit 1
        fi
        find "$p" -name .git -prune -o -name '*.orig' -print -delete >/dev/null

        git -C "$p" add -A
        git -C "$p" commit -q -m "Apply $name (with fuzz)"

        applied=$((applied + 1))
    done

    [[ $applied -gt 0 ]] && echo "    $applied patch(es) applied"
done