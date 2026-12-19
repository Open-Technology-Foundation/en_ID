#!/usr/bin/env bash
# Checks of the project's scripts rather than the locale data: the test
# harness itself, strfmon formatting, Makefile guards, exit codes, and how
# the installers behave when piped.
# Runs unprivileged: the installer checks rely on being refused root.
set -euo pipefail
shopt -s inherit_errexit
declare -rx PATH=/usr/local/bin:/usr/bin:/bin

declare -- SCRIPT_PATH
SCRIPT_PATH=$(realpath -- "$0")
declare -r SCRIPT_PATH
declare -r SCRIPT_NAME=${SCRIPT_PATH##*/} TESTS_DIR=${SCRIPT_PATH%/*}
declare -r REPO_DIR=${TESTS_DIR%/*}

if [[ -t 1 && -t 2 ]]; then
  declare -r RED=$'\033[0;31m' GREEN=$'\033[0;32m' NC=$'\033[0m'
else
  declare -r RED='' GREEN='' NC=''
fi

declare -i CHECKS_RUN=0 CHECKS_PASSED=0
declare -- WORK_DIR=''

die() {
  local -i code=$1
  local -- msg
  shift
  for msg in "$@"; do >&2 printf '%s: %s\n' "$SCRIPT_NAME" "$msg"; done
  exit "$code"
}

# shellcheck disable=SC2317,SC2329 # invoked via trap
cleanup() {
  local -i exitcode=${1:-$?}
  trap - EXIT
  [[ -z $WORK_DIR ]] || rm -rf -- "$WORK_DIR"
  exit "$exitcode"
}

# expect_rc DESCRIPTION RC COMMAND [ARG...]
# Passes when COMMAND exits with status RC. On failure, shows the tail of
# the command's output so the reason is visible without a rerun.
expect_rc() {
  local -- description=$1 output
  local -i expected=$2 actual=0
  shift 2
  CHECKS_RUN+=1
  output=$("$@" 2>&1 </dev/null) || actual=$?
  if ((actual == expected)); then
    CHECKS_PASSED+=1
    printf '%sPASS%s %s\n' "$GREEN" "$NC" "$description"
  else
    printf '%sFAIL%s %s: exit %d, expected %d\n' "$RED" "$NC" "$description" "$actual" "$expected"
    [[ -z $output ]] || tail -n 5 <<<"$output" | sed 's/^/  /'
  fi
}

# Predicates for expect_rc; each returns 0 when the script behaves.
exists()  { [[ -e $1 ]]; }
is_file() { [[ -f $1 ]]; }

# Mutating only currency_symbol must fail exactly that one LC_MONETARY test
# with "Actual:   XX", not fail all tests due to LOCPATH/AppArmor errors.
mutant_fails_only_currency_symbol() {
  local -- mutant=$1 out
  local -i rc=0
  out=$("$mutant"/tests/test_en_ID.sh LC_MONETARY 2>&1 </dev/null) || rc=$?
  ((rc == 1)) \
    && grep -qF -- 'Actual:   XX' <<<"$out" \
    && grep -qE -- 'Failed: .*1($|[^0-9])' <<<"$out" \
    && grep -qE -- 'Passed: .*16($|[^0-9])' <<<"$out"
}

# Piped into bash, as documented, $0 is "bash"; the script must still name itself.
names_itself_when_piped() {
  local -- out
  # The exit status is checked by other checks; only the output matters here
  out=$(bash < "$1" 2>&1) ||:
  grep -q -- "^$1: " <<<"$out"
}

# Half a script must run nothing, not even the root check.
runs_nothing_when_cut_off() {
  local -- out
  local -i size
  size=$(stat -c %s -- "$1") || return 2
  # A syntax error at the cut is the expected outcome, so its status is ignored
  out=$(head -c "$((size / 2))" -- "$1" | bash 2>&1) ||:
  ! grep -q -- 'must be run as root' <<<"$out"
}

# Verify rendered libc strfmon(3) output against build/en_ID.UTF-8.
strfmon_matches() {
  local -- fmt=$1 val=$2 expected=$3 actual
  actual=$(LOCPATH="$REPO_DIR"/build LC_ALL=en_ID.UTF-8 python3 - "$fmt" "$val" <<'PY_STRFMON'
import ctypes, locale, sys
locale.setlocale(locale.LC_ALL, "")
libc = ctypes.CDLL("libc.so.6")
libc.strfmon.argtypes = [ctypes.c_char_p, ctypes.c_size_t, ctypes.c_char_p, ctypes.c_double]
libc.strfmon.restype = ctypes.c_ssize_t
buf = ctypes.create_string_buffer(128)
if libc.strfmon(buf, len(buf), sys.argv[1].encode("ascii"), float(sys.argv[2])) < 0:
  sys.exit(1)
sys.stdout.write(buf.value.decode("utf-8"))
PY_STRFMON
  ) || return 1
  [[ $actual == "$expected" ]]
}

# Every installer must carry the same release VERSION.
installer_versions_match() {
  local -- installer version first=''
  for installer in install-ubuntu.sh install-fedora.sh install-arch.sh; do
    version=$(sed -nE -- 's/^declare -r (.* )?VERSION=([0-9]+\.[0-9]+\.[0-9]+)( .*)?$/\2/p' \
      "$installer") || return 1
    [[ -n $version ]] || return 1
    if [[ -z $first ]]; then
      first=$version
    elif [[ $version != "$first" ]]; then
      return 1
    fi
  done
}

# Test groups
# The suite must test the build it is given, even where en_ID is installed.
check_test_harness() {
  local -- mutant=$WORK_DIR/mutant nobuild=$WORK_DIR/nobuild
  mkdir -p -- "$mutant" "$nobuild" || die 5 "Failed to create ${mutant@Q} and ${nobuild@Q}"
  cp -R -- Makefile localedata tests "$mutant"/ || die 5 "Failed to copy the tree to ${mutant@Q}"
  sed -i -- 's/^currency_symbol .*/currency_symbol       "XX"/' "$mutant"/localedata/en_ID \
    || die 5 "Failed to mutate ${mutant@Q}/localedata/en_ID"
  make -s -C "$mutant" compile >/dev/null || die 1 "Failed to compile the mutant in ${mutant@Q}"
  expect_rc 'suite fails only currency_symbol when mutated' 0 \
    mutant_fails_only_currency_symbol "$mutant"

  cp -R -- tests "$nobuild"/ || die 5 "Failed to copy tests/ to ${nobuild@Q}"
  expect_rc 'suite reports a missing build' 3 "$nobuild"/tests/test_en_ID.sh
  expect_rc 'unknown category is an argument error' 22 tests/test_en_ID.sh LC_BOGUS
  expect_rc 'space-separated category string is rejected' 22 \
    tests/test_en_ID.sh 'LC_MONETARY LC_NUMERIC'
}

# Check rendered monetary output via libc strfmon(3) against the build.
check_strfmon() {
  if ! command -v python3 >/dev/null; then
    return 0
  fi
  expect_rc 'strfmon %n positive: Rp1,234,567.89' 0 \
    strfmon_matches %n 1234567.89 Rp1,234,567.89
  expect_rc 'strfmon %n negative: -Rp1,234,567.89' 0 \
    strfmon_matches %n -1234567.89 -Rp1,234,567.89
  expect_rc 'strfmon %i positive: IDR 1,234,567.89' 0 \
    strfmon_matches %i 1234567.89 'IDR 1,234,567.89'
  expect_rc 'strfmon %i negative: -IDR 1,234,567.89' 0 \
    strfmon_matches %i -1234567.89 '-IDR 1,234,567.89'
}

# make must behave the same from any directory, handle spaces, and stage DESTDIR.
check_makefile() {
  local -- elsewhere=$WORK_DIR/elsewhere stage="$WORK_DIR/stage dir"
  mkdir -p -- "$elsewhere" || die 5 "Failed to create ${elsewhere@Q}"
  expect_rc 'make compiles from another directory' 0 \
    make -s -C "$elsewhere" -f "$REPO_DIR"/Makefile compile
  expect_rc 'no stray build directory is left there' 1 exists "$elsewhere"/build
  expect_rc 'staged install writes only under DESTDIR (with spaces)' 0 \
    make -s DESTDIR="$stage" install
  expect_rc 'staged install placed the source' 0 \
    is_file "$stage"/usr/share/i18n/locales/en_ID
  expect_rc 'install-persistent rejects custom LOCALEDIR' 2 \
    make -s LOCALEDIR=/tmp/locales install-persistent
  expect_rc 'install-persistent rejects non-empty DESTDIR' 2 \
    make -s DESTDIR="$stage" install-persistent
}

# Scripts that change the system must refuse to run when they should not.
check_refusals() {
  expect_rc 'install test refuses without the opt-in variable' 22 tests/test_install.sh
  expect_rc 'install test refuses without root' 13 env EN_ID_TEST_DISPOSABLE=1 tests/test_install.sh
  expect_rc 'ensure-persistence needs root' 13 ./ensure-persistence.sh
  expect_rc 'uninstall needs root' 13 ./uninstall.sh
}

# The documented install pipes an installer into 'sudo bash'.
check_installers() {
  local -- installer
  expect_rc 'all installers declare the same VERSION' 0 installer_versions_match
  for installer in install-ubuntu.sh install-fedora.sh install-arch.sh; do
    expect_rc "$installer needs root" 13 bash -- "$installer"
    expect_rc "$installer rejects a plain-http source" 22 \
      env EN_ID_REPO_URL=http://example.org/x.git bash -- "$installer"
    expect_rc "$installer names itself when piped" 0 names_itself_when_piped "$installer"
    expect_rc "$installer does nothing when cut off" 0 runs_nothing_when_cut_off "$installer"
  done
}

main() {
  ((EUID)) || die 1 'Run as an ordinary user: the installer checks rely on being refused root'
  cd -- "$REPO_DIR" || die 3 "Cannot enter ${REPO_DIR@Q}"
  trap 'cleanup $?' EXIT
  WORK_DIR=$(mktemp -d) || die 5 'Failed to create a temporary directory'

  check_test_harness
  check_strfmon
  check_makefile
  check_refusals
  check_installers

  printf 'Checks passed: %d of %d\n' "$CHECKS_PASSED" "$CHECKS_RUN"
  ((CHECKS_PASSED == CHECKS_RUN)) || exit 1
}

main "$@"
#fin
