#!/bin/sh
# Prints what the current environment can do. Agents run it before any action
# that depends on Xcode. It changes nothing and always exits with 0.

environment=local
xcode=no
simulator=no
booted=
xcodebuild_running=no

# Claude Code sets CLAUDE_CODE_REMOTE=true in its cloud environments.
if [ "${CLAUDE_CODE_REMOTE:-}" = "true" ] || [ "$(uname -s)" != "Darwin" ]; then
  environment=cloud
elif xcodebuild -version >/dev/null 2>&1; then
  # A build or test run of any session on this Mac, also of another project.
  if pgrep -x xcodebuild >/dev/null 2>&1; then xcodebuild_running=yes; fi
  # Fails when only the Command Line Tools are selected.
  xcode=yes
  if xcrun simctl list devices available 2>/dev/null | grep -q "iPhone"; then
    simulator=yes
  fi
  booted=$(xcrun simctl list devices booted 2>/dev/null | grep '(Booted)' | sed 's/^ *//; s/ *(Booted).*$//')
fi

echo "environment=$environment"
echo "xcode=$xcode"
echo "simulator=$simulator"
echo "xcodebuild_running=$xcodebuild_running"
if [ -n "$booted" ]; then
  echo "booted_simulators=$(printf '%s\n' "$booted" | wc -l | tr -d ' ')"
  printf '%s\n' "$booted" | sed 's/^/  /'
else
  echo "booted_simulators=0"
fi
