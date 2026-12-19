#!/usr/bin/env bash
# Install the en_ID locale and make it the system default.
# For Arch Linux and derivatives.
set -euo pipefail
shopt -s inherit_errexit
declare -rx PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

# Named literally: piped into bash, as documented, $0 is "bash"
declare -r SCRIPT_NAME=install-arch.sh VERSION=2.4.0
declare -r REPO_URL=${EN_ID_REPO_URL:-https://github.com/Open-Technology-Foundation/en_ID.git}
declare -r LOCALE_CONF=/etc/locale.conf ENVIRONMENT=/etc/environment

declare -i VERBOSE=1
declare -- TEMP_DIR=''

if [[ -t 1 && -t 2 ]]; then
  declare -r RED=$'\033[0;31m' GREEN=$'\033[0;32m' YELLOW=$'\033[0;33m' CYAN=$'\033[0;36m' NC=$'\033[0m'
else
  declare -r RED='' GREEN='' YELLOW='' CYAN='' NC=''
fi

# Message functions
_msg() {
  local -- prefix="$SCRIPT_NAME:" msg
  case ${FUNCNAME[1]} in
    info)    prefix+=" $CYAN◉$NC" ;;
    warn)    prefix+=" $YELLOW▲$NC" ;;
    success) prefix+=" $GREEN✓$NC" ;;
    error)   prefix+=" $RED✗$NC" ;;
    *)       ;;
  esac
  for msg in "$@"; do >&2 printf '%s %s\n' "$prefix" "$msg"; done
}
info()    { ((VERBOSE)) || return 0; _msg "$@"; }
warn()    { _msg "$@"; }
success() { ((VERBOSE)) || return 0; _msg "$@"; }
error()   { _msg "$@"; }
die()     { (($# < 2)) || error "${@:2}"; exit "${1:-0}"; }

# Cleanup on exit
# shellcheck disable=SC2317,SC2329 # invoked via trap
cleanup() {
  local -i exitcode=${1:-$?}
  trap - EXIT
  [[ -z $TEMP_DIR ]] || rm -rf -- "$TEMP_DIR"
  exit "$exitcode"
}
trap 'cleanup $?' EXIT

# Installation functions
# Avoid upgrading glibc in isolation (Arch does not support partial upgrades)
# when localedef and the locale sources are already present.
install_packages() {
  local -a pkgs=()
  command -v git >/dev/null || pkgs+=(git)
  command -v make >/dev/null || pkgs+=(make)
  if ! command -v localedef >/dev/null || [[ ! -f /usr/share/i18n/locales/en_GB ]]; then
    pkgs+=(glibc)
  fi
  ((${#pkgs[@]})) || return 0
  info "Installing required packages: ${pkgs[*]}"
  pacman -S --needed --noconfirm "${pkgs[@]}" \
    || die 18 "Failed to install: ${pkgs[*]}"
}

# Clones the release matching this installer, then installs the locale and
# makes it survive package updates.
install_locale() {
  TEMP_DIR=$(mktemp -d) || die 5 'Failed to create a temporary directory'
  info "Downloading en_ID v$VERSION"
  timeout 300 git clone --quiet --depth 1 --branch "v$VERSION" -- "$REPO_URL" "$TEMP_DIR"/en_ID \
    || die 1 "Failed to download en_ID v$VERSION from ${REPO_URL@Q}"
  make -C "$TEMP_DIR"/en_ID install-persistent || die 1 'Installation failed'
}

# Keeps the first backup, which holds the settings from before en_ID.
backup_settings() {
  local -- file=$1
  if [[ -f $file.backup ]]; then
    info "Existing backup $file.backup preserved"
  elif [[ -f $file ]]; then
    cp -- "$file" "$file".backup || die 5 "Failed to back up ${file@Q}"
    info "Backed up current locale settings to $file.backup"
  fi
}

# Releases up to 2.2.1 wrote twelve LC_* lines, and up to 2.1.0 LC_ALL as well.
# LANG alone sets the default.
strip_legacy_lc() {
  local -- file
  for file in "$@"; do
    [[ -f $file ]] || continue
    sed -i --follow-symlinks -E -e "/^LC_[A-Z]+=['\"]?en_ID\.(UTF-8|utf8)['\"]?$/d" -- "$file" \
      || die 5 "Failed to update ${file@Q}"
  done
}

# A last line without a newline would merge with an appended one.
end_with_newline() {
  local -- file=$1
  [[ -s $file && -n $(tail -c 1 -- "$file") ]] || return 0
  printf '\n' >> "$file" || die 5 "Failed to write ${file@Q}"
}

# Ensures a file carries a single LANG=en_ID.UTF-8 line without touching
# unrelated settings or rewriting an already-clean file.
set_lang_line() {
  local -- file=$1
  local -i lang_lines=0 rc=0
  if [[ -f $file ]]; then
    lang_lines=$(grep -cE -- '^LANG=' "$file") || rc=$?
    ((rc <= 1)) || die 5 "Failed to read ${file@Q}"
    if ((lang_lines == 1)) && grep -qxF -- 'LANG=en_ID.UTF-8' "$file"; then
      return 0
    fi
    if ((lang_lines)); then
      sed -i --follow-symlinks -E -e '/^LANG=/d' -- "$file" \
        || die 5 "Failed to update ${file@Q}"
    fi
  fi
  end_with_newline "$file"
  printf 'LANG=en_ID.UTF-8\n' >> "$file" || die 5 "Failed to write ${file@Q}"
}

set_default_lang()     { set_lang_line "$LOCALE_CONF"; }
set_environment_lang() { set_lang_line "$ENVIRONMENT"; }

main() {
  local -- sample

  [[ $REPO_URL =~ ^(https://|file:///) ]] \
    || die 22 "Invalid repository URL ${REPO_URL@Q}" \
              'EN_ID_REPO_URL must start with https:// (or file:/// for a local clone)'
  ((EUID == 0)) || die 13 'This script must be run as root or with sudo'

  info "Installing en_ID v$VERSION as the system default locale"
  install_packages
  install_locale
  backup_settings "$LOCALE_CONF"
  strip_legacy_lc "$LOCALE_CONF" "$ENVIRONMENT"
  set_default_lang
  set_environment_lang

  success 'Installation complete: en_ID is the system default locale'
  warn 'Log out and back in, or reconnect over SSH, for the new default to take effect'
  # Fresh bash + builtin printf: glibc never reloads a locale archive created
  # after startup, and Ubuntu 26.04's uutils date(1) ignores LC_TIME %x
  sample=$(LC_ALL=en_ID.UTF-8 bash -c 'printf "%(%x = %A, %d %B %Y)T\n" -1') \
    || sample='unavailable'
  info "Date format sample: $sample"
  warn 'If your initramfs carries locale settings, regenerate it: mkinitcpio -P'
}

main "$@"
#fin
