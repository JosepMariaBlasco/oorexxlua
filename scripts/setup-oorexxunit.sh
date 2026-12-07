#!/usr/bin/env bash
# setup-oorexxunit.sh: fetch ooRexx's own test framework (ooRexxUnit) into
# $ORXLUA_WORK/oorexxunit/ (ORXLUA_WORK: the directory that contains the clone),
# from test/trunk.  It is not part of this repository: it is CPL 1.0
# (ooRexx's licence) and is obtained on demand, as ooRexx.
#
#   OOREXXUNIT_REV  SVN revision of test/trunk (default: the newest, as
#                   oorexx-bridges' CONVENTIONS.md, *Which ooRexx*, asks; the
#                   CI gives the one its sources job saw)
#   OOREXXUNIT_DIR  target directory (default $ORXLUA_WORK/oorexxunit)
#
# Files: OOREXXUNIT.CLS (test/trunk/framework), ooTest.frm, worker.rex and
# testOORexx.rex (test/trunk).  Used by tests/run.sh.  Fetched with curl over
# SourceForge's Subversion HTTP interface (the same bytes as `svn export`), so
# no Subversion client is needed; with one, the newest revision is named.
set -euo pipefail
WORK=${ORXLUA_WORK:-$(cd "$(dirname "$0")/../.." && pwd)}   # the directory that contains the clone
BASE=https://svn.code.sf.net/p/oorexx/code-0
REV=${OOREXXUNIT_REV:-}
if [ -z "$REV" ] && command -v svn > /dev/null; then
  REV=$(svn info --show-item last-changed-revision "$BASE/test/trunk" 2> /dev/null || true)
fi
DIR=${OOREXXUNIT_DIR:-$WORK/oorexxunit}
if [ -n "$REV" ]; then SVN="$BASE/!svn/bc/$REV/test/trunk"; else SVN="$BASE/test/trunk"; fi
mkdir -p "$DIR"
get() { curl -sSfL --retry 3 --retry-all-errors -o "$DIR/$(basename "$1")" "$SVN/$1"; }
get framework/OOREXXUNIT.CLS
for f in ooTest.frm worker.rex testOORexx.rex CPLv1.0.txt; do get "$f"; done
echo "ooRexxUnit test/trunk ${REV:+r}${REV:-(newest)} in $DIR"
