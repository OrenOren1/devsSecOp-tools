#!/usr/bin/env bash
# shellcheck disable=SC2016 # backticks below are Markdown, not command substitution
# PR guardrails. Inputs come from env: BASE (base branch), LABELS (JSON array).
set -euo pipefail

has_label() { jq -e --arg l "$1" 'index($l) != null' <<<"$LABELS" >/dev/null; }
fail=0

git fetch --no-tags --quiet origin "$BASE"
changed=$(git diff --name-only "origin/$BASE...HEAD")
added=$(git diff --unified=0 "origin/$BASE...HEAD" | grep -E '^\+[^+]' || true)

echo "### PR guardrails" >> "$GITHUB_STEP_SUMMARY"

# 1. Exception files: accepting risk must be a visible, deliberate decision.
exception_files=$(grep -E '(^|/)(\.checkov\.baseline|\.trivyignore(\.yaml)?|\.gitleaks\.toml|\.gitleaksignore|\.semgrepignore|zizmor\.yml)$' <<<"$changed" || true)
# 2. Inline suppressions added in this PR.
inline=$(grep -E 'nosemgrep|checkov:skip|tflint-ignore|gitleaks:allow|zizmor: ignore' <<<"$added" || true)

if [[ -n "$exception_files$inline" ]]; then
  {
    echo "This PR changes security exceptions:"
    if [[ -n "$exception_files" ]]; then sed 's/^/- file: `/; s/$/`/' <<<"$exception_files"; fi
    if [[ -n "$inline" ]]; then sed 's/^+[[:space:]]*/- inline: `/; s/$/`/' <<<"$inline"; fi
  } >> "$GITHUB_STEP_SUMMARY"
  if has_label security-exception; then
    echo "Label \`security-exception\` present: exception accepted for review." >> "$GITHUB_STEP_SUMMARY"
  else
    echo "::error title=Security exception needs approval::Add the 'security-exception' label and explain the risk in the PR description."
    fail=1
  fi
fi

# 3. Pipeline changes: the pipeline is a target, so changes get a closer look.
pipeline=$(grep -E '^\.github/(workflows|actions)/|^\.github/dependabot\.yml$|^\.github/CODEOWNERS$' <<<"$changed" || true)
if [[ -n "$pipeline" ]]; then
  echo "::warning title=Pipeline change::This PR changes CI configuration. Review for new permissions, triggers and unpinned actions."
  { echo "Pipeline files changed:"; sed 's/^/- `/; s/$/`/' <<<"$pipeline"; } >> "$GITHUB_STEP_SUMMARY"
fi

if [[ $fail -eq 0 ]]; then echo "All guardrails passed." >> "$GITHUB_STEP_SUMMARY"; fi
exit $fail
