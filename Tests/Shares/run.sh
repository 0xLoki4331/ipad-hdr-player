#!/bin/bash
# Checks reading shared folders against Samba on this Mac, once plain and once with signed messages, as Windows can ask for.
set -euo pipefail
cd "$(dirname "$0")"
cp ../../Engine/Sources/Engine/Shares.swift Sources/Check/
swift build &
build=$!
brew install --quiet samba
wait $build
smbd=$(ls "$(brew --prefix samba)"/sbin/*smbd | head -1)
passwd=$(ls "$(brew --prefix samba)"/bin/*smbpasswd | head -1)
for signing in default mandatory; do
  echo "== signing: $signing"
  root=$(cd "$(mktemp -d)" && pwd -P)
  mkdir "$root/films" "$root/state"
  cat > "$root/smb.conf" <<CONF
[global]
  server role = standalone server
  server signing = $signing
  ntlm auth = ntlmv2-only
  pid directory = $root/state
  lock directory = $root/state
  state directory = $root/state
  cache directory = $root/state
  private dir = $root/state
  ncalrpc dir = $root/state/rpc
  log file = $root/state/log
[films]
  path = $root/films
  read only = yes
CONF
  printf 'right\nright\n' | sudo "$passwd" -c "$root/smb.conf" -s -a "$USER"
  stop="sudo pkill -f '$root/smb.conf' || true; sleep 1"
  start="sudo '$smbd' -D -s '$root/smb.conf'; sleep 2"
  sh -c "$start"
  .build/debug/Check "$root/films" "$stop; $start" || { sudo tail -40 "$root"/state/log*; exit 1; }
  sh -c "$stop"
done
