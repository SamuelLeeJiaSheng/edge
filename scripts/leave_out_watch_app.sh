#!/bin/bash
# Takes the Watch companion out of this copy's Runner target: the embed step and
# the dependency that builds it. For builds signed by a free account, which has
# no registered Apple Watch to make a profile from. Never commit the result.
set -eu
project=ios/Runner.xcodeproj/project.pbxproj
sed -e '/^	*FADE0002FADE0002FADE0002 .*,$/d' -e '/^	*FADE0004FADE0004FADE0004 .*,$/d' "$project" > "$project.tmp"
removed=$(( $(wc -l < "$project") - $(wc -l < "$project.tmp") ))
if [ "$removed" -ne 2 ]; then
  rm -f "$project.tmp"
  echo "Expected to take out 2 lines, found $removed. Nothing was changed." >&2
  exit 1
fi
mv "$project.tmp" "$project"
