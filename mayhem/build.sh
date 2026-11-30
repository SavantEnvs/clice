#!/usr/bin/env bash
# mayhem/build.sh — build clice (the CLI every target drives) with Bazel, sanitized.
#
# Air-gapped re-run (SPEC §6.5): Bazel's output root and repository cache are at the fixed,
# $HOME-independent /opt/toolchains/bazel/cache, filled by the first (online) build, and the
# resolved MODULE.bazel.lock (gitignored upstream) is kept there too and restored into a cleaned
# tree, so module resolution and every download come from the cache on a re-run.
set -euo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH

: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}" ; : "${CXX:=clang++}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${SRC:=/mayhem}"
: "${BAZEL:=/opt/toolchains/bazel/bin/bazel}"
CACHE=/opt/toolchains/bazel/cache
cd "$SRC"

# Restore the resolved lockfile into a cleaned tree.
if [ ! -f MODULE.bazel.lock ] && [ -f "$CACHE/MODULE.bazel.lock" ]; then
  cp "$CACHE/MODULE.bazel.lock" MODULE.bazel.lock
fi

mkdir -p out
# LeakSanitizer off at build time (leaks are not the bug class fuzzed here).
LSAN_OBJ=
if [[ "$SANITIZER_FLAGS" == *address* ]]; then
  $CXX $SANITIZER_FLAGS $DEBUG_FLAGS -c mayhem/lsan_off.cc -o out/lsan_off.o
  LSAN_OBJ="$SRC/out/lsan_off.o"
fi

args=(--repository_cache="$CACHE/repo"
      --spawn_strategy=local
      --jobs="$MAYHEM_JOBS"
      --copt=-gdwarf-3 --host_copt=-gdwarf-3)
# upstream's Debug config is its ASan build (ASan libclang from xclang, mimalloc override off).
if [[ "$SANITIZER_FLAGS" == *address* ]]; then
  args+=(--config=Debug); type=Debug
else
  type=RelWithDebInfo
fi
for f in $SANITIZER_FLAGS; do
  case "$f" in -g*) continue ;; esac
  args+=(--copt="$f" --linkopt="$f")
done
[ -n "$LSAN_OBJ" ] && args+=(--linkopt="$LSAN_OBJ")
# Coverage for Mayhem: AFL++-compatible SanCov (trace-pc-guard) on everything Bazel compiles for the
# target (clice's own sources and its from-source deps, e.g. toml++ and the JSON reader), with AFL++'s
# runtime (afl-compiler-rt.o: the guard callbacks, the shared-memory map and the forkserver) linked in,
# so the Mayhemfiles run it as `afl: true` targets. Mayhem does not read plain SanCov counters
# (-fsanitize=fuzzer-no-link) in a binary with no libFuzzer entry point: it traced that build
# black-box. Target config only (--copt, not --host_copt). xclang's prebuilt libclang stays
# uninstrumented. Clang's own flag is used rather than afl-clang-fast because Bazel compiles with
# xclang's clang 23, which can't load AFL++'s LLVM-19 passes. Without __AFL_SHM_ID set the runtime is
# inert, so test.sh and the plain CLI behave as before.
AFL_RT=/usr/lib/afl/afl-compiler-rt.o
test -f "$AFL_RT"
args+=(--copt=-fsanitize-coverage=trace-pc-guard --linkopt="$AFL_RT")

# DWARF <= 3 (SPEC §6.2 item 10): clice's own code is compiled with -gdwarf-3 (and ThinLTO code
# generation is told the same), but xclang ships its libclang and compiler-rt archives prebuilt with
# DWARF 5 (as are its libc++/libc++abi/libunwind and sysroot objects). Fetch them, then strip their debug info before the first link so the linked clice carries only
# DWARF 3; their symbols stay, so backtraces still name libclang functions.
args+=(--linkopt=-Wl,-mllvm,-dwarf-version=3)
"$BAZEL" --output_user_root="$CACHE/root" --bazelrc="$SRC/mayhem/mayhem.bazelrc" build --nobuild "${args[@]}" //:bin/clice
OBJCOPY=$(PATH="$PATH:/usr/lib/llvm-19/bin" command -v llvm-objcopy)
B=("$BAZEL" --output_user_root="$CACHE/root" --bazelrc="$SRC/mayhem/mayhem.bazelrc")
ext="$("${B[@]}" info "${args[@]}" output_base)/external"
# strip_prebuilt: strip every prebuilt archive/object in every xclang repo (incl. usr/lib/asan/, the
# ASan libc++/libc++abi that --config=Debug links); reports how many files changed. A file is
# replaced only when stripping changes it, so a re-run leaves stripped archives (and the link) alone.
strip_prebuilt() {
  local n=0 a
  while IFS= read -r -d '' a; do
    "$OBJCOPY" --strip-debug "$a" "$a.tmp" 2>/dev/null || { rm -f "$a.tmp"; continue; }
    if cmp -s "$a" "$a.tmp"; then rm -f "$a.tmp"; else mv -f "$a.tmp" "$a"; n=$((n+1)); fi
  done < <(find -L "$ext"/xclang++xclang+* -type f \( -name '*.a' -o -name '*.o' \) -print0 2>/dev/null)
  echo "stripped debug info from $n prebuilt xclang file(s)" >&2
}
# `build --nobuild` does not extract the toolchain repo (ASan runtime, ASan libc++); fetch it and the
# libclang repos explicitly so they are stripped BEFORE the first link (Bazel's action cache does not
# notice later edits to external files, so stripping after a link would never relink).
"${B[@]}" fetch --repository_cache="$CACHE/repo" \
  --repo=@@xclang++xclang+xclang_x86_64-unknown-linux-gnu \
  --repo=@@xclang++xclang+libclang_asan_x86_64-unknown-linux-gnu \
  --repo=@@xclang++xclang+libclang
strip_prebuilt
"${B[@]}" build "${args[@]}" //:bin/clice
cp -f MODULE.bazel.lock "$CACHE/MODULE.bazel.lock" 2>/dev/null || true

# Stable path for the Mayhemfiles and test.sh: out/clice/{bin/clice,lib/clang/23}
ln -sfn "$(readlink -f "build/$type/bin")" out/clice
test -x out/clice/bin/clice
"$BAZEL" --output_user_root="$CACHE/root" --bazelrc="$SRC/mayhem/mayhem.bazelrc" shutdown || true
