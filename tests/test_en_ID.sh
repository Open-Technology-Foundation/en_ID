#!/usr/bin/env bash
# Test suite for the en_ID locale.
# Tests the compiled build in ../build by default. Set EN_ID_TEST_INSTALLED=1
# to test the locale installed on this system instead.
# Usage: test_en_ID.sh [CATEGORY|all]
set -euo pipefail
shopt -s inherit_errexit
declare -rx PATH=/usr/local/bin:/usr/bin:/bin

declare -- SCRIPT_PATH
SCRIPT_PATH=$(realpath -- "$0")
declare -r SCRIPT_PATH
declare -r SCRIPT_NAME=${SCRIPT_PATH##*/} TESTS_DIR=${SCRIPT_PATH%/*}
declare -r BUILD_DIR=${TESTS_DIR%/*}/build

declare -ra CATEGORIES=(
  LC_IDENTIFICATION LC_MONETARY LC_NUMERIC LC_TIME LC_TIME_EXT LC_MESSAGES
  LC_PAPER LC_TELEPHONE LC_ADDRESS LC_NAME LC_MEASUREMENT
  LC_CTYPE LC_COLLATE
)

if [[ -t 1 && -t 2 ]]; then
  declare -r RED=$'\033[0;31m' GREEN=$'\033[0;32m' YELLOW=$'\033[1;33m' NC=$'\033[0m'
else
  declare -r RED='' GREEN='' YELLOW='' NC=''
fi

# Every test command runs under this environment; build mode adds LOCPATH.
declare -a LOCALE_ENV=(LC_ALL=en_ID.UTF-8)
declare -A LOCALE_VALUES=()
declare -i USE_NL_LANGINFO=0 TESTS_PASSED=0 TESTS_FAILED=0

die() {
  local -i code=$1
  local -- msg
  shift
  for msg in "$@"; do >&2 printf '%s: %s\n' "$SCRIPT_NAME" "$msg"; done
  exit "$code"
}

[[ ${EN_ID_TEST_INSTALLED:-0} == [01] ]] \
  || die 22 "EN_ID_TEST_INSTALLED must be 0 or 1, not ${EN_ID_TEST_INSTALLED@Q}"
declare -ri TEST_INSTALLED=${EN_ID_TEST_INSTALLED:-0}

# Anchor locale -a matches to whole lines (bare name or with a codeset suffix).
has_locale() {
  local -- list=$1 name=$2
  [[ $'\n'$list$'\n' == *$'\n'"$name"$'\n'* || $'\n'$list$'\n' == *$'\n'"$name".* ]]
}

is_known_category() {
  local -- item
  [[ $1 == all ]] && return 0
  for item in "${CATEGORIES[@]}"; do
    [[ $item == "$1" ]] && return 0
  done
  return 1
}

# Ubuntu 26.04 confines /usr/bin/locale with AppArmor (/etc/apparmor.d/locale),
# denying read access to custom LOCPATH directories. Fall back to glibc's public
# nl_langinfo(3) ABI via python3 so build-mode tests work on both 24.04 and 26.04.
load_nl_langinfo() {
  local -- key val
  command -v python3 >/dev/null \
    || die 18 'locale(1) cannot read LOCPATH and python3 is unavailable for libc nl_langinfo fallback'
  while IFS= read -r -d '' key && IFS= read -r -d '' val; do
    LOCALE_VALUES[$key]=$val
  done < <(env "${LOCALE_ENV[@]}" python3 - <<'PY_LOCALE'
import ctypes, locale, sys

locale.setlocale(locale.LC_ALL, "")
libc = ctypes.CDLL("libc.so.6")
libc.nl_langinfo.argtypes = [ctypes.c_int]
libc.nl_langinfo.restype = ctypes.c_void_p

# Public glibc ABI constants from <langinfo.h> and <bits/locale.h>:
# (category_id, item_index, kind) where kind is:
# s=string, b=signed byte*, u=unsigned byte*, w=uint32 ptr value, g=grouping, ampm=AM;PM
items = {
  "charmap":            (0, 14, "s"),
  "int_curr_symbol":    (4, 0,  "s"),
  "currency_symbol":    (4, 1,  "s"),
  "mon_decimal_point":  (4, 2,  "s"),
  "mon_thousands_sep":  (4, 3,  "s"),
  "mon_grouping":       (4, 4,  "g"),
  "positive_sign":      (4, 5,  "s"),
  "negative_sign":      (4, 6,  "s"),
  "int_frac_digits":    (4, 7,  "b"),
  "frac_digits":        (4, 8,  "b"),
  "p_cs_precedes":      (4, 9,  "b"),
  "p_sep_by_space":     (4, 10, "b"),
  "n_cs_precedes":      (4, 11, "b"),
  "n_sep_by_space":     (4, 12, "b"),
  "p_sign_posn":        (4, 13, "b"),
  "n_sign_posn":        (4, 14, "b"),
  "int_p_sep_by_space": (4, 17, "b"),
  "int_n_sep_by_space": (4, 19, "b"),
  "decimal_point":      (1, 0,  "s"),
  "thousands_sep":      (1, 1,  "s"),
  "grouping":           (1, 2,  "g"),
  "am_pm":              (2, 38, "ampm"),
  "t_fmt_ampm":         (2, 43, "s"),
  "week-ndays":         (2, 101, "u"),
  "week-1stday":        (2, 102, "w"),
  "week-1stweek":       (2, 103, "u"),
  "first_weekday":      (2, 104, "u"),
  "first_workday":      (2, 105, "u"),
  "date_fmt":           (2, 108, "s"),
  "yesexpr":            (5, 0,  "s"),
  "noexpr":             (5, 1,  "s"),
  "yesstr":             (5, 2,  "s"),
  "nostr":              (5, 3,  "s"),
  "height":             (7, 0,  "w"),
  "width":              (7, 1,  "w"),
  "name_fmt":           (8, 0,  "s"),
  "postal_fmt":         (9, 0,  "s"),
  "country_name":       (9, 1,  "s"),
  "country_ab2":        (9, 3,  "s"),
  "country_ab3":        (9, 4,  "s"),
  "country_car":        (9, 5,  "s"),
  "country_num":        (9, 6,  "w"),
  "country_isbn":       (9, 7,  "s"),
  "lang_name":          (9, 8,  "s"),
  "lang_ab":            (9, 9,  "s"),
  "lang_term":          (9, 10, "s"),
  "lang_lib":           (9, 11, "s"),
  "tel_int_fmt":        (10, 0, "s"),
  "tel_dom_fmt":        (10, 1, "s"),
  "int_select":         (10, 2, "s"),
  "int_prefix":         (10, 3, "s"),
  "measurement":        (11, 0, "u"),
  "title":              (12, 0, "s"),
  "source":             (12, 1, "s"),
  "language":           (12, 7, "s"),
  "territory":          (12, 8, "s"),
}

out = sys.stdout.buffer
for key, (cat, idx, kind) in items.items():
  ptr = libc.nl_langinfo((cat << 16) | idx)
  if kind == "s":
    val = ctypes.string_at(ptr).decode("utf-8") if ptr else ""
  elif kind == "b":
    val = str(ctypes.c_byte.from_address(ptr).value)
  elif kind == "u":
    val = str(ctypes.c_ubyte.from_address(ptr).value)
  elif kind == "w":
    val = str(ptr & 0xffffffff)
  elif kind == "g":
    raw = ctypes.string_at(ptr)
    val = ";".join("-1" if byte == 127 else str(byte) for byte in raw) if raw else "-1"
  else:
    am = ctypes.string_at(ptr).decode("utf-8")
    pm = ctypes.string_at(libc.nl_langinfo((cat << 16) | (idx + 1))).decode("utf-8")
    val = f"{am};{pm}"
  out.write(key.encode("utf-8") + b"\0" + val.encode("utf-8") + b"\0")
PY_LOCALE
  )
  ((${#LOCALE_VALUES[@]})) || die 1 'Failed to load locale keywords via libc nl_langinfo'
}

# Report helpers
report_result() {
  local -- description=$1 expected=$2 actual=$3
  local -i rc=$4
  if ((rc == 0)) && [[ $actual == "$expected" ]]; then
    printf 'Testing %s... %sPASSED%s\n' "$description" "$GREEN" "$NC"
    TESTS_PASSED+=1
  else
    printf 'Testing %s... %sFAILED%s\n' "$description" "$RED" "$NC"
    printf '  Expected: %s\n  Actual:   %s\n' "$expected" "$actual"
    ((rc == 0)) || printf '  Exit:     %d\n' "$rc"
    TESTS_FAILED+=1
  fi
}

# run_test DESCRIPTION EXPECTED COMMAND [ARG...]
# Runs COMMAND under the locale being tested; standard input reaches COMMAND.
run_test() {
  local -- description=$1 expected=$2 actual
  local -i rc=0
  shift 2
  # stderr is captured so a failing command shows its reason under "Actual:"
  actual=$(env "${LOCALE_ENV[@]}" "$@" 2>&1) || rc=$?
  report_result "$description" "$expected" "$actual" "$rc"
}

# run_key DESCRIPTION EXPECTED KEYWORD
# Queries a locale keyword via locale(1), or via libc nl_langinfo when
# locale(1) cannot read LOCPATH (Ubuntu 26.04 AppArmor profile).
run_key() {
  local -- description=$1 expected=$2 keyword=$3
  if ((USE_NL_LANGINFO)); then
    if [[ -v LOCALE_VALUES[$keyword] ]]; then
      report_result "$description" "$expected" "${LOCALE_VALUES[$keyword]}" 0
    else
      report_result "$description" "$expected" "missing keyword ${keyword@Q}" 1
    fi
  else
    run_test "$description" "$expected" locale "$keyword"
  fi
}

# run_strftime DESCRIPTION EXPECTED FORMAT EPOCH
# Uses bash's builtin printf %()T in a fresh process so glibc strftime(3) is
# tested directly; Ubuntu 26.04's uutils date(1) ignores LC_TIME for %x and %c.
run_strftime() {
  local -- description=$1 expected=$2 fmt=$3 epoch=$4
  # shellcheck disable=SC2016 # $1 and $2 expand in the inner bash
  run_test "$description" "$expected" TZ=UTC bash -c 'printf "$1" "$2"' _ "%($fmt)T" "$epoch"
}

heading() { printf '\n%sTesting %s%s\n' "$YELLOW" "$1" "$NC"; }

# Category tests
test_identification() {
  heading LC_IDENTIFICATION
  run_key title 'English language locale for Indonesia' title
  run_key source 'Yayasan Teknologi Terbuka Indonesia' source
  run_key language English language
  run_key territory Indonesia territory
}

test_monetary() {
  heading LC_MONETARY
  run_key 'currency symbol' Rp currency_symbol
  run_key int_curr_symbol 'IDR ' int_curr_symbol
  run_key mon_decimal_point . mon_decimal_point
  run_key mon_thousands_sep , mon_thousands_sep
  run_key p_cs_precedes 1 p_cs_precedes
  run_key n_cs_precedes 1 n_cs_precedes
  run_key n_sign_posn 1 n_sign_posn
  run_key frac_digits 2 frac_digits
  run_key int_frac_digits 2 int_frac_digits
  run_key mon_grouping 3 mon_grouping
  run_key p_sign_posn 1 p_sign_posn
  run_key p_sep_by_space 0 p_sep_by_space
  run_key n_sep_by_space 0 n_sep_by_space
  run_key int_p_sep_by_space 1 int_p_sep_by_space
  run_key int_n_sep_by_space 1 int_n_sep_by_space
  run_key positive_sign '' positive_sign
  run_key negative_sign - negative_sign
}

test_numeric() {
  heading LC_NUMERIC
  run_key decimal_point . decimal_point
  run_key thousands_sep , thousands_sep
  run_key grouping 3 grouping
  # Bash builtin printf calls glibc printf(3); uutils printf ignores grouping
  # shellcheck disable=SC2016 # $1 and $2 expand in the inner bash
  run_test 'integer format' 1,234,567 bash -c 'printf "$1" "$2"' _ "%'d" 1234567
  # shellcheck disable=SC2016 # $1 and $2 expand in the inner bash
  run_test 'decimal format' 1,234,567.89 bash -c 'printf "$1" "$2"' _ "%'.2f" 1234567.89
}

test_time() {
  heading LC_TIME
  # 2024-01-15 14:30:45 UTC (1705329045); week 2024-01-07..13 UTC (Sun..Sat)
  run_strftime 'date format' 2024-01-15 %x 1705329045
  run_strftime 'time format' 14:30:45 %X 1705329045
  run_strftime 'abbreviated Sunday' Sun %a 1704628800
  run_strftime 'abbreviated Monday' Mon %a 1704715200
  run_strftime 'abbreviated Tuesday' Tue %a 1704801600
  run_strftime 'abbreviated Wednesday' Wed %a 1704888000
  run_strftime 'abbreviated Thursday' Thu %a 1704974400
  run_strftime 'abbreviated Friday' Fri %a 1705060800
  run_strftime 'abbreviated Saturday' Sat %a 1705147200
  run_strftime 'full Sunday' Sunday %A 1704628800
  run_strftime 'full Monday' Monday %A 1704715200
  run_strftime 'full Tuesday' Tuesday %A 1704801600
  run_strftime 'full Wednesday' Wednesday %A 1704888000
  run_strftime 'full Thursday' Thursday %A 1704974400
  run_strftime 'full Friday' Friday %A 1705060800
  run_strftime 'full Saturday' Saturday %A 1705147200
  run_strftime 'abbreviated January' Jan %b 1705329045
  run_strftime 'abbreviated December' Dec %b 1735117500
  run_strftime 'full January' January %B 1705329045
  run_strftime 'full December' December %B 1735117500
}

test_time_extended() {
  heading 'LC_TIME Extended'
  run_key first_weekday 2 first_weekday
  run_key first_workday 2 first_workday
  run_key am_pm 'AM;PM' am_pm
  run_key t_fmt_ampm '%I:%M:%S %p' t_fmt_ampm
  run_strftime 'datetime format' 'Mon 2024-01-15 14:30:45' %c 1705329045
  # ISO 8601 weeks: 7 days, Monday start, week 1 holds the first Thursday
  run_key week-ndays 7 week-ndays
  run_key week-1stday 19971130 week-1stday
  run_key week-1stweek 4 week-1stweek
  run_key date_fmt '%a %Y-%m-%d %T %Z' date_fmt
  run_test 'default date output' 'Mon 2024-01-15 14:30:45 UTC' TZ=UTC date -d @1705329045
  run_strftime '12-hour time' '02:30:45 PM' %r 1705329045
}

test_messages() {
  heading LC_MESSAGES
  run_key yesexpr '^[+1yY]' yesexpr
  run_key noexpr '^[-0nN]' noexpr
  run_key yesstr yes yesstr
  run_key nostr no nostr
}

test_paper() {
  heading LC_PAPER
  run_key 'paper height' 297 height
  run_key 'paper width' 210 width
}

test_telephone() {
  heading LC_TELEPHONE
  run_key tel_int_fmt '+%c %a %l' tel_int_fmt
  # Domestic numbers carry the trunk prefix 0
  run_key tel_dom_fmt '(0%a) %l' tel_dom_fmt
  run_key int_prefix 62 int_prefix
  # Indonesia has no single international prefix; these are the operators' codes
  run_key int_select '001,008,007,009' int_select
}

test_address() {
  heading LC_ADDRESS
  run_key country_ab2 ID country_ab2
  run_key country_ab3 IDN country_ab3
  run_key country_num 360 country_num
  run_key country_name Indonesia country_name
  run_key country_car RI country_car
  run_key country_isbn 979 country_isbn
  run_key lang_name English lang_name
  run_key lang_ab en lang_ab
  run_key lang_term eng lang_term
  run_key lang_lib eng lang_lib
  run_key postal_fmt '%f%N%a%N%d%N%b%N%s %h %e %r%N%T %z%N%c%N' postal_fmt
}

test_name() {
  heading LC_NAME
  run_key name_fmt '%d%t%g%t%m%t%f' name_fmt
}

test_measurement() {
  heading LC_MEASUREMENT
  # 1 is metric
  run_key measurement 1 measurement
}

test_ctype() {
  heading LC_CTYPE
  run_key charmap UTF-8 charmap
  run_test 'UTF-8 letter class' 1 grep -c '[[:alpha:]]' <<<'é'
}

test_collate() {
  heading LC_COLLATE
  run_test 'collation order' $'a\nA\nb\nB' sort <<<$'B\nb\nA\na'
}

run_category() {
  case $1 in
    LC_IDENTIFICATION) test_identification ;;
    LC_MONETARY)       test_monetary ;;
    LC_NUMERIC)        test_numeric ;;
    LC_TIME)           test_time ;;
    LC_TIME_EXT)       test_time_extended ;;
    LC_MESSAGES)       test_messages ;;
    LC_PAPER)          test_paper ;;
    LC_TELEPHONE)      test_telephone ;;
    LC_ADDRESS)        test_address ;;
    LC_NAME)           test_name ;;
    LC_MEASUREMENT)    test_measurement ;;
    LC_CTYPE)          test_ctype ;;
    LC_COLLATE)        test_collate ;;
    *)                 die 22 "Unknown category ${1@Q}" ;;
  esac
}

main() {
  local -- category=${1:-all} all probe

  is_known_category "$category" \
    || die 22 "Unknown category ${category@Q}" \
              "Usage: $SCRIPT_NAME [CATEGORY|all]" \
              "Categories: ${CATEGORIES[*]}"

  if ((TEST_INSTALLED)); then
    all=$(locale -a) || die 1 'locale -a failed, so installation cannot be checked'
    has_locale "$all" en_ID || die 3 'en_ID is not installed on this system'
    printf 'Testing installed locale en_ID.UTF-8\n'
  else
    [[ -d $BUILD_DIR/en_ID.UTF-8 ]] || die 3 "No build in ${BUILD_DIR@Q}; run 'make compile'"
    LOCALE_ENV+=(LOCPATH="$BUILD_DIR")
    printf 'Testing build %s\n' "$BUILD_DIR/en_ID.UTF-8"
    # locale's warning text, not its exit status, tells whether LOCPATH is readable
    probe=$(env "${LOCALE_ENV[@]}" locale charmap 2>&1) ||:
    if [[ $probe == *'Cannot set'* ]]; then
      USE_NL_LANGINFO=1
      load_nl_langinfo
      printf 'Using libc nl_langinfo via python3 (locale(1) cannot read LOCPATH)\n'
    fi
  fi

  if [[ $category == all ]]; then
    for category in "${CATEGORIES[@]}"; do run_category "$category"; done
  else
    run_category "$category"
  fi

  printf '\nPassed: %s%d%s\n' "$GREEN" "$TESTS_PASSED" "$NC"
  printf 'Failed: %s%d%s\n' "$RED" "$TESTS_FAILED" "$NC"
  ((TESTS_FAILED == 0)) || exit 1
}

main "$@"
#fin
