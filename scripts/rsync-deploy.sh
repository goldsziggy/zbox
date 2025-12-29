#!/usr/bin/env bash
# Rsync helper to push the full cartridge system + plugin to a remote host.

set -euo pipefail

HOST="${HOST:-zbox@192.168.1.33}"
DEST="${DEST:-~/zbox}"
SSH_OPTS=${SSH_OPTS:-}

echo "Deploying to ${HOST}:${DEST}"
echo "Using SSH_OPTS: ${SSH_OPTS:-<none>}"

rsync -avz --delete \
  --exclude '.git' \
  --exclude 'target/' \
  ${RSYNC_EXCLUDES:-} \
  $SSH_OPTS \
  ./ "${HOST}:${DEST}/"

echo "Done."
