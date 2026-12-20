#!/usr/bin/env bash
# Self-test for actions/pr-guardrails: builds throwaway repos and checks the verdicts.
set -euo pipefail
script="$1"
export GITHUB_STEP_SUMMARY=/dev/null
work=$(mktemp -d)
git -C "$work" init -q -b main
git -C "$work" -c user.name=t -c user.email=t@t commit -q --allow-empty -m base
git clone -q "$work" "$work/clone"
cd "$work/clone"
git config user.name t; git config user.email t@t

expect() { # expect <exit-code> <labels-json> <description>
  local want=$1 labels=$2 desc=$3 got=0
  BASE=main LABELS="$labels" "$script" >/dev/null 2>&1 || got=$?
  if [[ $got -ne $want ]]; then echo "FAIL: $desc (exit $got, want $want)"; exit 1; fi
  echo "ok: $desc"
}

git checkout -q -b clean origin/main; echo hi > a.txt; git add -A; git commit -qm clean
expect 0 '[]' "plain change passes"

git checkout -q -b baseline origin/main; echo '{}' > .checkov.baseline; git add -A; git commit -qm b
expect 1 '[]' "baseline change without label is blocked"
expect 0 '["security-exception"]' "baseline change with label passes"

git checkout -q -b inline origin/main; echo 'x = 1  # nosemgrep: rule' > a.py; git add -A; git commit -qm i
expect 1 '[]' "inline suppression without label is blocked"
