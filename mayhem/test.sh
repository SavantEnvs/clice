#!/usr/bin/env bash
# mayhem/test.sh — known-answer checks of the clice CLI build.sh produced: each runs a subcommand
# on a fixed input from mayhem/testdata and asserts values in its JSON output. (Upstream's own
# suites need node/pixi and a second, unsanitized Bazel build; these exercise the same CLI.)
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${SRC:=/mayhem}"
cd "$SRC"
emit_ctrf() {
  local tool="$1" passed="$2" failed="$3" skipped="${4:-0}" pending="${5:-0}" other="${6:-0}"
  local tests=$(( passed + failed + skipped + pending + other ))
  cat > "${CTRF_REPORT:-$SRC/ctrf-report.json}" <<JSON
{
  "results": {
    "tool": { "name": "$tool" },
    "summary": {
      "tests": $tests,
      "passed": $passed,
      "failed": $failed,
      "pending": $pending,
      "skipped": $skipped,
      "other": $other
    }
  }
}
JSON
  printf 'CTRF {"results":{"tool":{"name":"%s"},"summary":{"tests":%d,"passed":%d,"failed":%d,"pending":%d,"skipped":%d,"other":%d}}}\n' \
    "$tool" "$tests" "$passed" "$failed" "$pending" "$skipped" "$other"
  [ "$failed" -eq 0 ]
}


CLICE="$SRC/out/clice/bin/clice"
[ -x "$CLICE" ] || { echo "missing $CLICE — run mayhem/build.sh" >&2; emit_ctrf clice-cli 0 1; exit 1; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
cp mayhem/testdata/symbols.cpp mayhem/testdata/db.json "$T/"
passed=0; failed=0
check() { # check <name> <expected substring> <cmd...>
  local name="$1" want="$2"; shift 2
  local got; got=$(cd "$T" && "$@" 2>/dev/null)
  if [[ "$got" == *"$want"* ]]; then passed=$((passed+1)); echo "PASS $name"
  else failed=$((failed+1)); echo "FAIL $name: want $want"; echo "  got: ${got:0:400}"; fi
}
check symbols-struct '"name":"Point","detail":"struct","kind":"Struct"' "$CLICE" inspect document-symbols symbols.cpp
check symbols-func '"name":"add","detail":"int (int a, int b)","kind":"Function"' "$CLICE" inspect document-symbols symbols.cpp
check symbols-ns '"name":"ns","detail":"","kind":"Namespace","range":{"begin":0,"end":88}' "$CLICE" inspect document-symbols symbols.cpp
check folding '"range":{"begin":13,"end":88},"kind":"namespace"' "$CLICE" inspect folding-range symbols.cpp
check tokens '{"range":{"begin":22,"end":27},"kind":"struct","modifiers":["definition","global"]}' "$CLICE" inspect semantic-tokens symbols.cpp
check convert '"-D","FOO=1","-I","/tmp/clice-test/include","-std=c++20","/tmp/clice-test/main.cpp"' "$CLICE" command convert db.json
emit_ctrf clice-cli "$passed" "$failed"
