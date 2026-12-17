#!/bin/sh
printf '%s\n' "$$" > "$0.pid"
printf 'ANTIGRAVITY_OPEN_URL: https://example.test/%s/queued\n' "${0##*/}"
while [ ! -f "$0.emit" ]; do
    [ -e "$0" ] || exit 0
    sleep 0.02
done
printf 'ANTIGRAVITY_OPEN_URL: https://example.test/%s/late\n' "${0##*/}"
while [ -e "$0" ]; do sleep 0.02; done
