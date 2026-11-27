#!/bin/zsh
# Compile the pure Shared Tabs files with the tests and run them. Exit code is non-zero on any failure.
set -e
cd "$(dirname "$0")/.."
setopt null_glob
sources=(SharedTabs/STRegistry.m SharedTabs/STRules.m SharedTabs/STLineRules.m)
existing=()
for f in $sources; do [[ -f $f ]] && existing+=$f; done
tests=(tests/*Tests.m)
bin=$(mktemp -t st-tests)
clang -fobjc-arc -framework Foundation -Wall -Werror -ISharedTabs -Itests \
    tests/TestMain.m $existing $tests -o "$bin"
set +e
"$bin"
result=$?
defaults delete st.tests >/dev/null 2>&1
rm -f "$bin"
exit $result
