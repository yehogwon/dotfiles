# Load gitsync from modules/gitsync, checking it out first on a checkout that predates it.
GITSYNC_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)"
if [[ ! -f "$GITSYNC_DIR/modules/gitsync/lib/gitsync.sh" ]] \
    && ! GIT_TERMINAL_PROMPT=0 git -C "$GITSYNC_DIR" submodule update --init --remote --checkout --quiet modules/gitsync < /dev/null; then
    printf '  ✗ could not check out modules/gitsync\n' >&2
    exit 1
fi
source "$GITSYNC_DIR/modules/gitsync/lib/gitsync.sh"
