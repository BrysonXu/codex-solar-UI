#!/bin/zsh
# Finder may not have the same PATH as an interactive terminal.
set -eu
cd -- "${0:A:h}"
for runtime in "${commands[node]:-}" /opt/homebrew/bin/node /usr/local/bin/node \
  /Applications/{ChatGPT,Codex}.app/Contents/Resources/node \
  "$HOME"/Applications/{ChatGPT,Codex}.app/Contents/Resources/node; do
  if [[ -x "$runtime" ]] && "$runtime" -e '
    const [major, minor] = process.versions.node.split(".").map(Number);
    const supported = major > 22 || (major === 22 && minor >= 4);
    process.exit(supported && typeof WebSocket === "function" ? 0 : 1);
  ' 2>/dev/null; then
    exec "$runtime" launch.mjs "$@"
  fi
done
print -u2 'Orbit 需要 Node.js 22.4 或更高版本，请安装后重试。'
exit 1
