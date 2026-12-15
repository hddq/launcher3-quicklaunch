#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SOURCE_REPO="${SOURCE_REPO:-hddq/launcher3-quicklaunch}"
SOURCE_BRANCH="${SOURCE_BRANCH:-master}"
XPOSED_REPO="${XPOSED_REPO:-Xposed-Modules-Repo/org.hddq.launcher3.quicklaunch}"
XPOSED_BRANCH="${XPOSED_BRANCH:-main}"

DRY_RUN=false
SYNC_METADATA=true
MIRROR_RELEASE=false
RELEASE_TAG=""
VERSION_CODE=""
VERSION_NAME=""
APK_PATH=""
NOTES_FILE=""

usage() {
    cat <<EOF
Usage: $0 [options]

Syncs README.md and SUMMARY, and optionally mirrors a release, to $XPOSED_REPO.

Options:
  --metadata-only           Only sync README.md and SUMMARY (default)
  --release-tag <tag>       Mirror an existing GitHub release from $SOURCE_REPO (e.g. v1.2)
  --version-code <code>     Version code for local APK release mirror (requires --version-name and --apk)
  --version-name <name>     Version name for local APK release mirror (e.g. 1.2)
  --apk <path>              Path to signed release APK to upload
  --notes-file <path>       Optional release notes file (defaults to fastlane changelog or GitHub release notes)
  --skip-metadata           Skip syncing README.md and SUMMARY
  --dry-run                 Generate files and print actions without pushing or creating releases
  -h, --help                Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --metadata-only)
            MIRROR_RELEASE=false
            shift
            ;;
        --release-tag)
            MIRROR_RELEASE=true
            RELEASE_TAG="$2"
            shift 2
            ;;
        --version-code)
            MIRROR_RELEASE=true
            VERSION_CODE="$2"
            shift 2
            ;;
        --version-name)
            MIRROR_RELEASE=true
            VERSION_NAME="$2"
            shift 2
            ;;
        --apk)
            MIRROR_RELEASE=true
            APK_PATH="$2"
            shift 2
            ;;
        --notes-file)
            NOTES_FILE="$2"
            shift 2
            ;;
        --skip-metadata)
            SYNC_METADATA=false
            shift
            ;;
        --dry-run)
            DRY_RUN=true
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

WORK_DIR="$(mktemp -d)"
cleanup() {
    rm -rf "$WORK_DIR"
}
trap cleanup EXIT

generate_metadata() {
    local out_dir="$1"
    local short_desc="$ROOT_DIR/fastlane/metadata/android/en-US/short_description.txt"
    local readme_src="$ROOT_DIR/README.md"
    local raw_base="https://raw.githubusercontent.com/${SOURCE_REPO}/${SOURCE_BRANCH}"

    if [[ ! -f "$short_desc" ]]; then
        echo "Missing $short_desc" >&2
        exit 1
    fi
    if [[ ! -f "$readme_src" ]]; then
        echo "Missing $readme_src" >&2
        exit 1
    fi

    # SUMMARY: single-line summary shown on the Xposed Module Repo front page
    tr -d '\r' < "$short_desc" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' > "$out_dir/SUMMARY"

    # README.md: rewrite relative asset/screenshot paths to raw GitHub URLs so no source/assets are uploaded
    sed -E \
        -e "s|src=\"assets/|src=\"${raw_base}/assets/|g" \
        -e "s|src=\"fastlane/|src=\"${raw_base}/fastlane/|g" \
        "$readme_src" > "$out_dir/README.md"

    cat >> "$out_dir/README.md" <<EOF

## Source Code & Issues

- Source code: [github.com/${SOURCE_REPO}](https://github.com/${SOURCE_REPO})
- Bug reports & feature requests: [Issues](https://github.com/${SOURCE_REPO}/issues)
EOF
}

sync_metadata() {
    local meta_dir="$WORK_DIR/metadata"
    mkdir -p "$meta_dir"
    generate_metadata "$meta_dir"

    if [[ "$DRY_RUN" == "true" ]]; then
        echo "=== [dry-run] Generated SUMMARY ==="
        cat "$meta_dir/SUMMARY"
        echo ""
        echo "=== [dry-run] Generated README.md ==="
        cat "$meta_dir/README.md"
        echo "=== [dry-run] Would sync README.md and SUMMARY to $XPOSED_REPO ($XPOSED_BRANCH) ==="
        return
    fi

    local repo_dir="$WORK_DIR/xposed-repo"
    local remote_url="https://github.com/${XPOSED_REPO}.git"
    if [[ -n "${GH_TOKEN:-}" ]]; then
        remote_url="https://x-access-token:${GH_TOKEN}@github.com/${XPOSED_REPO}.git"
    fi

    git clone "$remote_url" "$repo_dir"

    if git -C "$repo_dir" show-ref --verify --quiet "refs/remotes/origin/${XPOSED_BRANCH}"; then
        git -C "$repo_dir" checkout -B "$XPOSED_BRANCH" "origin/${XPOSED_BRANCH}"
    else
        git -C "$repo_dir" checkout --orphan "$XPOSED_BRANCH"
        git -C "$repo_dir" rm -rf . >/dev/null 2>&1 || true
    fi

    cp "$meta_dir/SUMMARY" "$repo_dir/SUMMARY"
    cp "$meta_dir/README.md" "$repo_dir/README.md"

    git -C "$repo_dir" add SUMMARY README.md
    if git -C "$repo_dir" diff --cached --quiet; then
        echo "Metadata in $XPOSED_REPO is already up to date."
        return
    fi

    git -C "$repo_dir" config user.name "${GIT_AUTHOR_NAME:-github-actions[bot]}"
    git -C "$repo_dir" config user.email "${GIT_AUTHOR_EMAIL:-41898282+github-actions[bot]@users.noreply.github.com}"
    git -C "$repo_dir" commit -m "docs: sync README.md and SUMMARY from ${SOURCE_REPO}"
    if ! git -C "$repo_dir" push origin "$XPOSED_BRANCH"; then
        git -C "$repo_dir" fetch origin "$XPOSED_BRANCH"
        git -C "$repo_dir" reset --hard "origin/${XPOSED_BRANCH}"
        cp "$meta_dir/SUMMARY" "$repo_dir/SUMMARY"
        cp "$meta_dir/README.md" "$repo_dir/README.md"
        git -C "$repo_dir" add SUMMARY README.md
        if git -C "$repo_dir" diff --cached --quiet; then
            echo "Metadata in $XPOSED_REPO is already up to date."
            return
        fi
        git -C "$repo_dir" commit -m "docs: sync README.md and SUMMARY from ${SOURCE_REPO}"
        git -C "$repo_dir" push origin "$XPOSED_BRANCH"
    fi
    echo "Synced README.md and SUMMARY to $XPOSED_REPO ($XPOSED_BRANCH)."
}

extract_version_code() {
    sed -n -E 's/^[[:space:]]*versionCode[[:space:]]*=*[[:space:]]*([0-9]+).*/\1/p'
}

resolve_release_inputs() {
    if [[ -n "$RELEASE_TAG" ]]; then
        if [[ -z "$VERSION_NAME" ]]; then
            VERSION_NAME="${RELEASE_TAG#v}"
        fi

        if [[ -z "$VERSION_CODE" ]]; then
            local gradle_at_tag
            if gradle_at_tag="$(git -C "$ROOT_DIR" show "${RELEASE_TAG}:app/build.gradle" 2>/dev/null)"; then
                VERSION_CODE="$(printf '%s\n' "$gradle_at_tag" | extract_version_code)"
            else
                VERSION_CODE="$(extract_version_code < "$ROOT_DIR/app/build.gradle")"
            fi
        fi

        if [[ -z "$APK_PATH" && "$DRY_RUN" != "true" ]]; then
            local dl_dir="$WORK_DIR/release-download"
            mkdir -p "$dl_dir"
            gh release download "$RELEASE_TAG" --repo "$SOURCE_REPO" --pattern '*.apk' --dir "$dl_dir"
            APK_PATH="$(find "$dl_dir" -maxdepth 1 -type f -name '*.apk' | sort | head -n 1)"
            if [[ -z "$APK_PATH" || ! -f "$APK_PATH" ]]; then
                echo "No .apk asset found in $SOURCE_REPO release $RELEASE_TAG." >&2
                exit 1
            fi
        fi

        if [[ -z "$NOTES_FILE" ]]; then
            local changelog_file="$ROOT_DIR/fastlane/metadata/android/en-US/changelogs/${VERSION_CODE}.txt"
            if [[ -f "$changelog_file" ]]; then
                NOTES_FILE="$changelog_file"
            elif [[ "$DRY_RUN" != "true" ]]; then
                NOTES_FILE="$WORK_DIR/release-notes.md"
                gh release view "$RELEASE_TAG" --repo "$SOURCE_REPO" --json body --jq '.body' > "$NOTES_FILE"
            fi
        fi
    else
        if [[ -z "$VERSION_CODE" || -z "$VERSION_NAME" || -z "$APK_PATH" ]]; then
            echo "When mirroring without --release-tag, --version-code, --version-name, and --apk are all required." >&2
            exit 1
        fi
        if [[ -z "$NOTES_FILE" ]]; then
            local changelog_file="$ROOT_DIR/fastlane/metadata/android/en-US/changelogs/${VERSION_CODE}.txt"
            if [[ -f "$changelog_file" ]]; then
                NOTES_FILE="$changelog_file"
            fi
        fi
    fi

    if [[ -z "$VERSION_CODE" || -z "$VERSION_NAME" ]]; then
        echo "Failed to resolve versionCode ('$VERSION_CODE') or versionName ('$VERSION_NAME')." >&2
        exit 1
    fi
}

mirror_release() {
    resolve_release_inputs

    local xposed_tag="${VERSION_CODE}-${VERSION_NAME// /_}"
    local release_title="${VERSION_NAME}"
    local notes_path="$WORK_DIR/final-notes.md"

    if [[ -n "$NOTES_FILE" && -f "$NOTES_FILE" && -s "$NOTES_FILE" ]]; then
        cp "$NOTES_FILE" "$notes_path"
    else
        printf 'Release %s\n' "$VERSION_NAME" > "$notes_path"
    fi

    local prerelease_args=()
    if [[ "$VERSION_NAME" == *-* ]]; then
        prerelease_args+=(--prerelease)
    fi

    if [[ "$DRY_RUN" == "true" ]]; then
        echo "=== [dry-run] Would mirror release to $XPOSED_REPO ==="
        echo "  Tag:        $xposed_tag"
        echo "  Title:      $release_title"
        echo "  Prerelease: $([[ ${#prerelease_args[@]} -gt 0 ]] && echo true || echo false)"
        echo "  APK:        ${APK_PATH:-<downloaded from $SOURCE_REPO@$RELEASE_TAG>}"
        echo "  Notes:"
        sed 's/^/    /' "$notes_path"
        return
    fi

    if [[ ! -f "$APK_PATH" ]]; then
        echo "APK file not found: $APK_PATH" >&2
        exit 1
    fi

    if gh release view "$xposed_tag" --repo "$XPOSED_REPO" >/dev/null 2>&1; then
        echo "Release $xposed_tag already exists on $XPOSED_REPO; skipping creation."
        return
    fi

    gh release create "$xposed_tag" "$APK_PATH" \
        --repo "$XPOSED_REPO" \
        --target "$XPOSED_BRANCH" \
        --title "$release_title" \
        --notes-file "$notes_path" \
        "${prerelease_args[@]}"

    echo "Published release $xposed_tag ($release_title) to $XPOSED_REPO."
}

if [[ "$SYNC_METADATA" == "true" ]]; then
    sync_metadata
fi

if [[ "$MIRROR_RELEASE" == "true" ]]; then
    mirror_release
fi
