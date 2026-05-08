#!/usr/bin/env bash

# Test suite for --clearenv environment variable isolation

set -xeuo pipefail

srcd=$(cd $(dirname "$0") && pwd)
. "${srcd}/libtest.sh"

echo "1..11"

test_num=1

# Test 1: Parent var not visible with --clearenv
eval_result=$(export PARENT_VAR=hidden && $RUN --clearenv /bin/sh -c 'echo -n "$PARENT_VAR"')
if [ "$eval_result" = "" ]; then
    echo "ok $test_num - parent environment variable hidden"
else
    echo "not ok $test_num - parent environment variable visible: $eval_result"
fi
test_num=$((test_num + 1))

# Test 2: Isolation with multiple parent vars
eval_result=$({
    for i in {1..10}; do
        export "VAR_$i=value_$i"
    done
    $RUN --clearenv /bin/sh -c 'env | wc -l'
})
if [ "$eval_result" -le 2 ]; then
    echo "ok $test_num - multiple parent vars isolated (found $eval_result vars)"
else
    echo "not ok $test_num - parent vars leaked (found $eval_result vars)"
fi
test_num=$((test_num + 1))

# Test 3: Single --setenv visible
eval_result=$($RUN --clearenv --setenv TEST=hello /bin/sh -c 'echo -n "$TEST"')
if [ "$eval_result" = "hello" ]; then
    echo "ok $test_num - single --setenv visible"
else
    echo "not ok $test_num - --setenv not visible: $eval_result"
fi
test_num=$((test_num + 1))

# Test 4: Multiple --setenv visible
eval_result=$($RUN --clearenv --setenv A=1 --setenv B=2 /bin/sh -c 'echo -n "$A:$B"')
if [ "$eval_result" = "1:2" ]; then
    echo "ok $test_num - multiple --setenv visible"
else
    echo "not ok $test_num - multiple --setenv not visible: $eval_result"
fi
test_num=$((test_num + 1))

# Test 5: LD_PRELOAD cleared
eval_result=$(export LD_PRELOAD=/lib/hook.so && $RUN --clearenv /bin/sh -c 'echo -n "$LD_PRELOAD"')
if [ "$eval_result" = "" ]; then
    echo "ok $test_num - LD_PRELOAD cleared"
else
    echo "not ok $test_num - LD_PRELOAD leaked: $eval_result"
fi
test_num=$((test_num + 1))

# Test 6: PATH cleared
eval_result=$(export PATH=/bin:/usr/bin && $RUN --clearenv /bin/sh -c 'echo -n "$PATH"')
if [ "$eval_result" = "" ]; then
    echo "ok $test_num - PATH cleared"
else
    echo "not ok $test_num - PATH leaked: $eval_result"
fi
test_num=$((test_num + 1))

# Test 7: Duplicate key override (last wins)
eval_result=$($RUN --clearenv --setenv X=first --setenv X=second /bin/sh -c 'echo -n "$X"')
if [ "$eval_result" = "second" ]; then
    echo "ok $test_num - duplicate key override (last wins)"
else
    echo "not ok $test_num - duplicate key not overridden: $eval_result"
fi
test_num=$((test_num + 1))

# Test 8: Empty value support
eval_result=$($RUN --clearenv --setenv EMPTY= /bin/sh -c 'test -z "$EMPTY" && echo -n "ok" || echo -n "fail"')
if [ "$eval_result" = "ok" ]; then
    echo "ok $test_num - empty value support"
else
    echo "not ok $test_num - empty value failed: $eval_result"
fi
test_num=$((test_num + 1))

# Test 9: Default behavior unchanged (without --clearenv)
eval_result=$(export MYVAR=visible && $RUN /bin/sh -c 'echo -n "$MYVAR"')
if [ "$eval_result" = "visible" ]; then
    echo "ok $test_num - default behavior unchanged (backward compatibility)"
else
    echo "not ok $test_num - default behavior changed: $eval_result"
fi
test_num=$((test_num + 1))

# Test 10: Flag combinations work
if command -v "$RUN" >/dev/null; then
    eval_result=$($RUN --clearenv --setenv X=1 /bin/sh -c 'echo -n "$X"')
    if [ "$eval_result" = "1" ]; then
        echo "ok $test_num - flag combinations work"
    else
        echo "not ok $test_num - flag combination failed: $eval_result"
    fi
else
    echo "ok $test_num - # SKIP (RUN not available)"
fi
test_num=$((test_num + 1))

# Test 11: Invalid format rejection
if $RUN --clearenv --setenv NOEQSIGN 2>&1 | grep -q "invalid.*format\|takes.*argument"; then
    echo "ok $test_num - invalid --setenv format rejected"
else
    echo "not ok $test_num - invalid format not rejected"
fi
test_num=$((test_num + 1))

echo "# All --clearenv tests complete"
