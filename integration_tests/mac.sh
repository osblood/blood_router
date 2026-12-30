# The few commands that macOS does not have, or has with other arguments. Does nothing on Linux.
if [ "$(uname -s)" = Darwin ]; then
  # Its old bash takes the braces of JSON in a nested text for a list.
  [ "${BASH_VERSINFO[0]}" -ge 4 ] || set +B
  command -v timeout >/dev/null || timeout() { perl -e 'alarm shift; exec @ARGV or exit 127' "$@"; }
  # `-w0` with a file: in one line already.
  base64() { if [ "${1:-}" = -w0 ] && [ $# -gt 1 ]; then command base64 -i "$2"; else command base64 "$@"; fi; }
  # Bytes, not letters.
  tr() { LC_ALL=C command tr "$@"; }
  # Only `date -d '+2 hours'` and the like, before the format.
  date() {
    local utc= by
    if [ "${1:-}" = -u ]; then utc=-u; shift; fi
    if [ "${1:-}" != -d ]; then command date $utc "$@"; return; fi
    by=$(printf %s "$2" | command sed -nE 's/^ *([+-]?) *([0-9]+) *(second|minute|hour|day|year)s?( ago)?$/\1 \2 \3\4/p' | awk '{s = $1 == "-" || / ago/ ? "-" : "+"; n = $1 ~ /[+-]/ ? $2 : $1; u = $1 ~ /[+-]/ ? $3 : $2; print s n (u == "minute" ? "M" : u == "second" ? "S" : u == "hour" ? "H" : u == "day" ? "d" : "y")}')
    [ -n "$by" ] || { echo "date: '$2' is not known here" >&2; return 1; }
    shift 2; command date $utc -v "$by" "$@"
  }
  # Its openssl is LibreSSL, which does not know the newer keys.
  for d in /opt/homebrew /usr/local; do [ ! -x $d/opt/openssl@3/bin/openssl ] || { PATH=$d/opt/openssl@3/bin:$PATH; break; }; done
  # No spaces before the number.
  wc() { command wc "$@" | command sed 's/^ *//'; }
  # Only `pgrep -fc`.
  pgrep() { shift; command pgrep -f "$@" | wc -l; }
  # Only `stat -c`, with %a and %s.
  stat() { local f=${2//%a/%Lp}; f=${f//%s/%z}; command stat -f "$f" "${@:3}"; }
  # Only `sed -i`.
  sed() { if [ "${1:-}" = -i ]; then shift; command sed -i '' "$@"; else command sed "$@"; fi; }
fi
