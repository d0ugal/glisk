#!/usr/bin/env bash
# Post (or update) the screenshot comment on a pull request.
#
# New captures are published to the ci-screenshots branch under pr-<n>/<sha>/
# so the comment can show them inline; the "before" images are the committed
# docs/screenshots at the PR's base commit. The branch is a single orphan
# commit, force-pushed, so it never accumulates history.
#
# usage: pr-comment.sh <pr number> <new dir> <changed list file>
#   env: GH_TOKEN, GITHUB_REPOSITORY, HEAD_SHA, BASE_SHA, RUN_URL
#   with no changes it only updates an existing comment, so PRs that don't
#   touch the UI stay quiet.
#
# usage: pr-comment.sh --cleanup <pr number>   (drop a closed PR's images)
set -euo pipefail

: "${GH_TOKEN:?}" "${GITHUB_REPOSITORY:?}"
BRANCH=ci-screenshots
MARKER="<!-- glisk-screenshots -->"
repo=$GITHUB_REPOSITORY

# publish <pr> [src dir]: replace pr-<n>/ on the branch with src (or drop it).
publish() {
	local pr=$1 src=${2:-} dir
	dir=$(mktemp -d)
	git -C "$dir" init -q
	git -C "$dir" remote add origin "https://x-access-token:$GH_TOKEN@github.com/$repo.git"
	for attempt in 1 2 3; do
		rm -rf "${dir:?}"/* && git -C "$dir" read-tree --empty
		local lease=""
		if git -C "$dir" fetch -q --depth 1 origin "$BRANCH" 2>/dev/null; then
			lease=$(git -C "$dir" rev-parse FETCH_HEAD)
			git -C "$dir" checkout -q FETCH_HEAD -- .
		fi
		rm -rf "${dir:?}/pr-$pr"
		if [[ -n $src ]]; then
			mkdir -p "$dir/pr-$pr/${HEAD_SHA:0:12}"
			cp "$src"/* "$dir/pr-$pr/${HEAD_SHA:0:12}/"
		fi
		git -C "$dir" add -A
		git -C "$dir" -c user.name="github-actions[bot]" \
			-c user.email="41898282+github-actions[bot]@users.noreply.github.com" \
			commit -q --allow-empty -m "screenshots for #$pr"
		# Each push is a fresh root commit; the lease stops two PRs' runs
		# from overwriting each other's images.
		if git -C "$dir" push -q --force-with-lease="$BRANCH:$lease" origin "HEAD:$BRANCH"; then
			rm -rf "$dir"
			return
		fi
		echo "push raced another run, retrying ($attempt)" >&2
		sleep $((attempt * 3))
	done
	echo "could not publish screenshots" >&2
	exit 1
}

existing_comment() {
	gh api "repos/$repo/issues/$1/comments" --paginate \
		-q ".[] | select(.body | startswith(\"$MARKER\")) | .id" | head -1
}

if [[ ${1:-} == --cleanup ]]; then
	publish "${2:?}"
	exit 0
fi

pr=${1:?usage: pr-comment.sh <pr> <new dir> <changed list>}
new=${2:?}
changed=${3:?}
: "${HEAD_SHA:?}" "${BASE_SHA:?}" "${RUN_URL:?}"
id=$(existing_comment "$pr")

if [[ ! -s $changed ]]; then
	[[ -z $id ]] && exit 0
	body="$MARKER
### 📸 Screenshots

No visual changes as of ${HEAD_SHA:0:7}. ([captures]($RUN_URL))"
else
	publish "$pr" "$new"
	after="https://raw.githubusercontent.com/$repo/$BRANCH/pr-$pr/${HEAD_SHA:0:12}"
	before="https://raw.githubusercontent.com/$repo/$BASE_SHA/docs/screenshots"
	body="$MARKER
### 📸 Screenshots

These captures differ from \`main\` as of ${HEAD_SHA:0:7}. ([all captures and the raw video]($RUN_URL))

| Before | After |
| --- | --- |"
	while read -r name; do
		[[ -z $name ]] && continue
		if gh api "repos/$repo/contents/docs/screenshots/$name?ref=$BASE_SHA" --silent 2>/dev/null; then
			old="<img src=\"$before/$name\" width=\"420\">"
		else
			old="_new_"
		fi
		body+="
| <sub>$name</sub><br>$old | <sub>$name</sub><br><img src=\"$after/$name\" width=\"420\"> |"
	done <"$changed"
	body+="

<details><summary>Demo GIF</summary>

![demo]($after/demo.gif)

</details>"
fi

if [[ -n $id ]]; then
	gh api -X PATCH "repos/$repo/issues/comments/$id" -f body="$body" --silent
else
	gh api -X POST "repos/$repo/issues/$pr/comments" -f body="$body" --silent
fi
