#!/usr/bin/env bash
# setup-oorexx.sh: build and install the ooRexx the bridge is built and
# tested against: ooRexx's main/trunk, from its Subversion repository, at its
# newest revision (oorexx-bridges' CONVENTIONS.md, *Which ooRexx*: nothing
# pinned while ooRexx 5.3.0 is in alpha).  The same script in the CI (Linux,
# macOS, Windows) and in a session.
#
#   scripts/setup-oorexx.sh [PREFIX]
#
#   PREFIX       where to install (default /usr/local on Linux, else required).
#                bin/, lib/ and include/ as build.sh expects them (on Windows
#                ooRexx installs flat: it goes into PREFIX/bin, and its api/
#                is copied to PREFIX/include and PREFIX/lib)
#   OOREXX_SRC   an export of main/trunk already made (the CI's sources job:
#                Windows and macOS have no svn); its build level is in
#                OOREXX_SRC/.orx-level.  Without it, main/trunk is exported
#                with svn into $ORXLUA_WORK/oorexx-src/rNNNNN
#   OOREXX_REV   the revision to export (default: the newest; HEAD too)
#
# An export is not a working copy: the revision (main/trunk's last-changed
# revision) is given to CMake as ORX_BLD_LVL, without which the build calls
# itself r0 and the Rexx Parser that comes with ooRexx refuses to load.
# Nothing is built if PREFIX has that revision already.  Under GitHub Actions
# PREFIX/bin goes into the PATH, and OOREXX_HOME and OOREXX_REV into the
# environment of the following steps.
#
# Needs: cmake and a C++ compiler (on Windows: Git Bash with MSVC's
# environment, ilammy/msvc-dev-cmd; Ninja if there is one, else NMake); on
# Linux the headers ooRexx asks for (libncurses-dev); svn without OOREXX_SRC.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
WORK=${ORXLUA_WORK:-$(cd "$ROOT/.." && pwd)}
SVN_URL=https://svn.code.sf.net/p/oorexx/code-0/main/trunk
case "$(uname -s)" in
  Linux) OS=Linux ;; Darwin) OS=macOS ;; MINGW*|MSYS*|CYGWIN*) OS=Windows ;; *) OS=other ;;
esac
PREFIX=${1:-}
if [ -z "$PREFIX" ]; then
  [ "$OS" = Linux ] || { echo "setup-oorexx.sh: give the PREFIX to install in" >&2; exit 2; }
  PREFIX=/usr/local
fi
mkdir -p "$PREFIX" && PREFIX=$(cd "$PREFIX" && pwd)

# svn_try COMMAND...: SourceForge now and then refuses a connection
svn_try() {
  local n=1
  until "$@"; do
    [ "$n" -lt 5 ] || { echo "setup-oorexx.sh: failed after $n attempts: $*" >&2; return 1; }
    echo "setup-oorexx.sh: attempt $n failed, again in $((n * 10)) s" >&2
    sleep $((n * 10)); n=$((n + 1))
  done
}

if [ -n "${OOREXX_SRC:-}" ]; then
  SRC=$(cd "$OOREXX_SRC" && pwd)
  REV=$(cat "$SRC/.orx-level")
else
  command -v svn > /dev/null || { echo "setup-oorexx.sh: no svn (or give OOREXX_SRC)" >&2; exit 2; }
  R=${OOREXX_REV:-HEAD}
  REV=$(svn_try svn info -r "$R" --show-item last-changed-revision "$SVN_URL")
  SRC=$WORK/oorexx-src/r$REV
  if [ ! -f "$SRC/CMakeLists.txt" ]; then
    rm -rf "$SRC.tmp"; mkdir -p "$WORK/oorexx-src"
    svn_try svn export -q --force -r "$REV" "$SVN_URL" "$SRC.tmp"
    echo "$REV" > "$SRC.tmp/.orx-level"
    mv "$SRC.tmp" "$SRC"
  fi
fi
case "$REV" in ''|*[!0-9]*) echo "setup-oorexx.sh: not a revision: \"$REV\"" >&2; exit 2 ;; esac

EXE=rexx; [ "$OS" = Windows ] && EXE=rexx.exe
have=$("$PREFIX/bin/$EXE" -v 2> /dev/null | sed -n '1s/.* r\([0-9][0-9]*\).*/\1/p' || true)
if [ "$have" = "$REV" ]; then
  echo "setup-oorexx.sh: ooRexx main/trunk r$REV is in $PREFIX already"
else
  echo "setup-oorexx.sh: ooRexx main/trunk r$REV -> $PREFIX${have:+ (replacing r$have)}"
  BLD=$WORK/oorexx-build/r$REV; LOG=$WORK/oorexx-build/r$REV-logs
  mkdir -p "$BLD" "$LOG"
  fail() { tail -40 "$LOG/$1.log"; echo "setup-oorexx.sh: $1 failed ($LOG/$1.log)" >&2; exit 1; }
  if [ "$OS" = Windows ]; then
    GEN=Ninja; command -v ninja > /dev/null || GEN="NMake Makefiles"
    cmake -G "$GEN" -S "$(cygpath -w "$SRC")" -B "$(cygpath -w "$BLD")" -DCMAKE_BUILD_TYPE=Release \
          -DBUILD_DOCS=OFF -DORX_BLD_LVL="$REV" > "$LOG/cmake.log" 2>&1 || fail cmake
    cmake --build "$(cygpath -w "$BLD")" > "$LOG/build.log" 2>&1 || fail build
    # ooRexx installs flat on Windows: binaries, rexx.img and .cls side by
    # side, headers and import libraries in api/
    cmake --install "$(cygpath -w "$BLD")" --prefix "$(cygpath -w "$PREFIX/bin")" > "$LOG/install.log" 2>&1 || fail install
    mkdir -p "$PREFIX/include" "$PREFIX/lib"
    cp "$PREFIX"/bin/api/*.h "$PREFIX/include/"
    cp "$PREFIX"/bin/api/*.lib "$PREFIX/lib/"
  else
    JOBS=$( (nproc || sysctl -n hw.ncpu) 2> /dev/null || echo 2)
    SUDO=""; [ -w "$PREFIX" ] || SUDO=sudo
    cmake -S "$SRC" -B "$BLD" -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$PREFIX" \
          -DORX_BLD_LVL="$REV" > "$LOG/cmake.log" 2>&1 || fail cmake
    cmake --build "$BLD" -j "$JOBS" > "$LOG/build.log" 2>&1 || fail build
    # a package of ooRexx in the same prefix would leave its own files behind
    if [ "$OS" = Linux ] && command -v dpkg > /dev/null && dpkg -s oorexx > /dev/null 2>&1 \
       && [ "$(dpkg -L oorexx | grep -m1 '/bin/rexx$')" = "$PREFIX/bin/rexx" ]; then
      echo "setup-oorexx.sh: removing the oorexx package installed in $PREFIX"
      $SUDO dpkg -r oorexx > /dev/null
    fi
    $SUDO cmake --install "$BLD" > "$LOG/install.log" 2>&1 || fail install
    if [ "$OS" = Linux ] && [ "$PREFIX" = /usr/local ]; then $SUDO ldconfig 2> /dev/null || true; fi
  fi
fi

if [ -n "${GITHUB_PATH:-}" ]; then
  if [ "$OS" = Windows ]; then cygpath -w "$PREFIX/bin" >> "$GITHUB_PATH"; else echo "$PREFIX/bin" >> "$GITHUB_PATH"; fi
  { echo "OOREXX_HOME=$PREFIX"; echo "OOREXX_REV=$REV"; } >> "$GITHUB_ENV"
  [ -z "${GITHUB_STEP_SUMMARY:-}" ] || echo "ooRexx: main/trunk **r$REV**, built from SVN" >> "$GITHUB_STEP_SUMMARY"
fi
"$PREFIX/bin/$EXE" -v | head -1
