#!/bin/zsh
set -eu
[[ $1 == app-server ]] || exit 2
IFS= read -r line
[[ $line == *initialize* ]] || exit 3
if [[ $CASE == fallback && ${2:-} == --stdio ]]; then exit 1; fi
if [[ $CASE == timeout ]]; then exec sleep 5; fi
if [[ $CASE == closed ]]; then exit 1; fi
echo '{"id":1,"result":{}}'
IFS= read -r line
[[ $line == *initialized* ]] || exit 4
IFS= read -r line
[[ $line == *account*rateLimits*read* ]] || exit 5
echo '{"method":"ignored"}'
case "$CASE" in
 error) echo '{"id":2,"error":{"message":"private detail"}}';;
 empty) echo '{"id":2,"result":{"rateLimits":{}}}';;
 invalid) echo '{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":true},"secondary":{"usedPercent":-10}}}}';;
 expired) echo '{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":10,"resetsAt":1600000000}}}}';;
 weekly|fallback) echo '{"id":2,"result":{"rateLimits":{"primary":{"windowDurationMins":10080,"usedPercent":3}}}}';;
 both) printf '%s' '{"id":2,"result":{"rateLimitsByLimitId":{"codex":'; sleep 0.03
 echo '{"primary":{"usedPercent":94,"windowDurationMins":300,"resetsAt":2100000000},"secondary":{"usedPercent":52}}}}}';;
 *) exit 6;;
esac
