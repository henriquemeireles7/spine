#!/bin/sh
# Exercise real manifests without modifying a developer checkout.
set -eu
root=$(pwd)
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
cp workspace.blood clot.json "$fixture"
for file in packages/*/package.blood starter-app/package.blood packages/cli/src/scaffold_git_tests.blood; do
  mkdir -p "$fixture/${file%/*}"
  cp "$file" "$fixture/$file"
done
cd "$fixture"
wall() { sh "$root/scripts/check-layer-wall.sh"; }
inputs() { bun --no-install "$root/scripts/check-test-inputs.ts"; }
reject() {
  if "$@" >result 2>&1; then
    echo "expected rejection for $case_name" >&2
    exit 1
  fi
  grep -Fq "$case_name" result || { cat result >&2; exit 1; }
}
wall
inputs
case_name='downstream reference'
for name in 'decidy.auth' 'getzeny.story' 'https://example.invalid/personal-indy.git'; do
  printf 'Dep { name: "%s" }\n' "$name" >packages/guard/package.blood
  reject wall
done
cp "$root/packages/guard/package.blood" packages/guard/
case_name='host provider'
printf 'provide {\n std.sys.Clock.Live\n}\n' >packages/guard/probe.blood
reject wall
mv packages/guard/probe.blood packages/guard/probe_tests.blood
wall
case_name='missing receipt input packages/mcp-kit/'
jq '(.steps[] | select(.id=="test-commerce-comms").inputs) -= ["packages/mcp-kit/"]' "$root/clot.json" >clot.json
reject inputs
case_name='missing receipt input packages/ui/package.blood'
jq '(.steps[] | select(.id=="test-observe-cli").inputs) -= ["packages/ui/package.blood"]' "$root/clot.json" >clot.json
reject inputs
case_name='inconsistent main test floor'
jq '.queue_policies[0].min_tests -= 1' "$root/clot.json" >clot.json
reject inputs
cp "$root/clot.json" .
case_name='missing receipt input packages/media/'
sed 's/deps: \[/deps: [ Dep { name: "getzeny.media", caps: [] }/' "$root/starter-app/package.blood" >starter-app/package.blood
reject inputs
echo "CI guard regression tests passed"
