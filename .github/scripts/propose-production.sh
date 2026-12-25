#!/usr/bin/env bash
# Keep one PR open that sets the production blog tag to the staging one
set -euo pipefail

branch=release/blog-production
file=apps/blog/production/kustomization.yaml

tag() { sed -nE 's/^ *newTag: ([^ ]+).*/\1/p' "apps/blog/$1/kustomization.yaml"; }
staging=$(tag staging)
production=$(tag production)

if [[ ! $staging =~ ^([0-9]+-)?[0-9a-f]{40}$ ]]; then
  echo "Unexpected staging tag: $staging" >&2
  exit 1
fi

pr=$(gh pr list --head "$branch" --base main --state open --json number --jq '.[0].number // empty')

if [[ $staging == "$production" ]]; then
  echo "Production already runs $staging"
  if [[ -n $pr ]]; then
    gh pr close "$pr" --comment "本番はすでにstagingと同じタグなので閉じる。"
  fi
  exit 0
fi

sha=${staging##*-}
title="chore: release blog ${sha:0:7} to production"
body="本番のblogを、stagingと同じイメージに更新する。

- [ ] https://staging.ktsu2i.dev で表示を確認した

タグ: \`$production\` → \`$staging\`
変更: https://github.com/ktsu2i/blog/compare/${production##*-}...$sha

マージするとFluxが本番に反映する。マージ前にstagingが更新されると、このPRも新しいタグに変わる。"

git switch -C "$branch"
sed -i.bak -E "s/^( *newTag: )[^ ]+/\1$staging/" "$file" && rm "$file.bak"
git -c user.name='github-actions[bot]' \
  -c user.email='41898282+github-actions[bot]@users.noreply.github.com' \
  commit -m "$title" -- "$file"
git push --force origin "$branch"

if [[ -n $pr ]]; then
  gh pr edit "$pr" --title "$title" --body "$body"
else
  gh pr create --head "$branch" --base main --title "$title" --body "$body"
fi
