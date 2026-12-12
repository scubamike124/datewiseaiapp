#!/bin/sh
set -eu

# A mounted Railway volume replaces /data and its image-layer ownership.
umask 077
if [ "$(id -u)" -eq 0 ]; then
    chown node:node /data
    chmod 0700 /data
    if [ "${KOKORO_USAGE_DB:-}" = /data/speech.sqlite ]; then
        for file in /data/speech.sqlite /data/speech.sqlite-journal /data/speech.sqlite-wal /data/speech.sqlite-shm; do
            if [ -L "$file" ]; then
                echo "Refusing symbolic link in the Kokoro quota ledger" >&2
                exit 1
            fi
            if [ -f "$file" ]; then
                chown node:node "$file"
                chmod 0600 "$file"
            fi
        done
    fi
    exec setpriv --reuid=node --regid=node --clear-groups --no-new-privs -- "$@"
fi
exec "$@"
