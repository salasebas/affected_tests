#!/bin/bash
set -eu
bash bench/cache/compile.sh
out="$PWD/build/cache79"
sed -i '' 's/final changes = await pending;/clock.reset(); final changes = await pending; stderr.writeln("git_wait_us ${clock.elapsedMicroseconds}");/' "$out/lib/src/plan.dart"
dart compile exe "$out/affected_tests.dart" -o "$out/profile"
for fixture in stream_transform/pkgs/stream_transform appflowy_editor; do
  echo "$fixture"
  cd "$out/build/bench/.cache/$fixture"
  for round in 1 2 3; do
    "$out/profile" select --base HEAD >/dev/null
  done
done
