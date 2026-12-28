#!/usr/bin/env bash
# CurseForge helpers for GitHub Actions.
#
#   scripts/curseforge.sh check            check the token and resolve the game versions
#   scripts/curseforge.sh upload <zip> <display name> <alpha|beta|release> <changelog>
#   scripts/curseforge.sh release <zip> <version> <alpha|beta|release> <changelog>
#
# release is Road to Sixty's: its zip as two files of the one project, for
# WoW Forever, asking for CF_REQUIRES, and for Classic Era and the Anniversary
# realms, asking for nothing (split-zip.py). CurseForge gives each player the
# one for their game.
#
# Environment:
#   CF_API_TOKEN      API token (legacy.curseforge.com > Account > API Tokens)
#   CF_PROJECT_ID     project ID (upload only)
#   CF_GAME_VERSIONS  optional override: comma-separated game versions, by
#                     name ("1.60.1") or ID. Normally unset: the versions come
#                     from "## Interface" in the toc, one for each client it
#                     lists (16001 is 1.60.1, 11509 is 1.15.9), which
#                     scripts/sync-version.ps1 keeps in step with the clients.
#   CF_TOC            optional: another addon's toc to take them from
#   CF_REQUIRES       optional: what CurseForge installs with it, as
#                     slug:projectID, several with commas between
#   CF_PART           release only: "forever" or "classic" for that file
#                     alone, when the other is up already; else both
set -euo pipefail

API="https://wow.curseforge.com/api"
TOC="${CF_TOC:-$(dirname "$0")/../RoadToSixty/RoadToSixty.toc}"

: "${CF_API_TOKEN:?CF_API_TOKEN is not set}"

if [ "${1:-}" = "release" ]; then
    zip="$2"; version="$3"; type="$4"; changelog="$5"
    parts="${CF_PART:-both}"; parts_asked="$parts"; up=""
    # (Forever's last, so that it is the project's newest file)
    case "$parts" in
        both) parts="classic forever" ;;
        classic|forever) ;;
        *) echo "CF_PART is \"$parts\", not forever, classic or both" >&2; exit 2 ;;
    esac
    split=$(mktemp -d)
    python3 "$(dirname "$0")/split-zip.py" "$zip" "$split"
    for part in $parts; do
        if [ ! -d "$split/$part" ]; then
            [ "$parts_asked" = "both" ] && continue
            echo "The zip is for no $part client, so there is no such file to upload" >&2
            exit 1
        fi
        name="Road to Sixty $version"; requires="${CF_REQUIRES:-}"
        if [ "$part" = "classic" ]; then name="$name (Classic Era and Anniversary)"; requires=""; fi
        # (each file's versions are those of its own toc)
        CF_GAME_VERSIONS="" CF_TOC=$(echo "$split/$part"/*.toc) CF_REQUIRES="$requires" \
            bash "$0" upload "$(echo "$split/$part"/*.zip)" "$name" "$type" "$changelog" || {
            echo >&2          # (the answer before it may not end its line, and GitHub reads these from the start of one)
            echo "::error::CurseForge did not get the $part file${up:+; the $up file is up}. When the cause is fixed, run the CurseForge check workflow with this tag and part=$([ -n "$up" ] && echo "$part" || echo "$parts_asked")." >&2
            exit 1
        }
        up="$part"
    done
    rm -rf "$split"
    exit 0
fi

if [ -z "${CF_GAME_VERSIONS:-}" ]; then
    interfaces=$(grep -m1 '^## Interface:' "$TOC" | sed 's/[^0-9,]//g')
    [ -z "$interfaces" ] && { echo "No ## Interface line in $TOC" >&2; exit 1; }
    IFS=',' read -ra listed <<< "$interfaces"
    versions=()
    for interface in "${listed[@]}"; do
        [ -z "$interface" ] && continue
        versions+=("$((interface / 10000)).$((interface / 100 % 100)).$((interface % 100))")
    done
    CF_GAME_VERSIONS=$(IFS=','; echo "${versions[*]}")
    echo "Game versions from the toc: interfaces $interfaces are $CF_GAME_VERSIONS" >&2
fi

# Prints the IDs for CF_GAME_VERSIONS as a JSON array. A name may match
# versions of several game flavours; all matches are printed to stderr so the
# log shows what was picked. Fails if an entry matches nothing.
resolve_versions() {
    local all ids="[]" wanted entry matches
    all=$(curl -sS --fail-with-body -H "X-Api-Token: $CF_API_TOKEN" "$API/game/versions")
    IFS=',' read -ra wanted <<< "$CF_GAME_VERSIONS"
    for entry in "${wanted[@]}"; do
        entry=$(echo "$entry" | xargs)
        [ -z "$entry" ] && continue
        if [[ "$entry" =~ ^[0-9]+$ ]]; then
            matches=$(jq -c --argjson id "$entry" '[.[] | select(.id == $id)]' <<< "$all")
        else
            matches=$(jq -c --arg name "$entry" '[.[] | select(.name == $name)]' <<< "$all")
        fi
        # A new patch can reach players before CurseForge lists it: use the
        # newest listed patch of the same major.minor below it, with a warning.
        if [ "$(jq length <<< "$matches")" = "0" ] && [[ "$entry" =~ ^([0-9]+\.[0-9]+)\.[0-9]+$ ]]; then
            fallback=$(jq -r --arg p "${BASH_REMATCH[1]}." '.[] | select(.name | startswith($p)) | .name' <<< "$all" \
                | { cat; echo "$entry"; } | sort -uV | grep -B1 -x -F "$entry" | head -n1)
            if [ -n "$fallback" ] && [ "$fallback" != "$entry" ]; then
                echo "::warning::CurseForge has no game version $entry yet; using $fallback" >&2
                matches=$(jq -c --arg name "$fallback" '[.[] | select(.name == $name)]' <<< "$all")
            fi
        fi
        if [ "$(jq length <<< "$matches")" = "0" ]; then
            echo "No CurseForge game version matches \"$entry\". Versions with a similar name:" >&2
            jq -r --arg p "${entry%%.*}." '.[] | select(.name | startswith($p)) | "  \(.name)  id \(.id)  type \(.gameVersionTypeID)"' <<< "$all" | sort -V | tail -n 40 >&2
            exit 1
        fi
        jq -r --arg e "$entry" '.[] | "Game version \"\($e)\": \(.name), id \(.id), type \(.gameVersionTypeID)"' <<< "$matches" >&2
        ids=$(jq -c --argjson m "$matches" '. + ($m | map(.id)) | unique' <<< "$ids")
    done
    echo "$ids"
}

case "${1:-}" in
    check)
        ids=$(resolve_versions)
        echo "Token works. Game version IDs to upload with: $ids"
        ;;
    upload)
        zip="$2"; name="$3"; type="$4"; changelog="$5"
        : "${CF_PROJECT_ID:?CF_PROJECT_ID is not set}"
        ids=$(resolve_versions)
        metadata=$(jq -n --arg name "$name" --arg type "$type" --arg changelog "$changelog" --argjson versions "$ids" \
            --arg requires "${CF_REQUIRES:-}" \
            '{displayName: $name, releaseType: $type, changelog: $changelog, changelogType: "markdown", gameVersions: $versions}
             + if $requires == "" then {} else {relations: {projects: [$requires | split(",")[] | split(":")
                 | {slug: .[0], projectID: .[1], type: "requiredDependency"}]}} end')
        echo "Uploading $zip to CurseForge project $CF_PROJECT_ID as $type: $metadata"
        # From a file: curl -F reads a ";" in a value as the start of an
        # option such as type=, which cut the JSON short at the first ";"
        # in the release notes. A file's content is sent as it is.
        meta_file=$(mktemp)
        printf '%s' "$metadata" > "$meta_file"
        curl -sS --fail-with-body \
            -H "X-Api-Token: $CF_API_TOKEN" \
            -F "metadata=<$meta_file;type=application/json" \
            -F "file=@$zip" \
            "$API/projects/$CF_PROJECT_ID/upload-file"
        rm -f "$meta_file"
        echo
        ;;
    *)
        echo "usage: $0 check | upload <zip> <display name> <alpha|beta|release> <changelog> | release <zip> <version> <alpha|beta|release> <changelog>" >&2
        exit 2
        ;;
esac
