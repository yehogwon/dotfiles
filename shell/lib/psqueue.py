"""squeue as a table; run by shell/bin/psqueue, which supplies rich and
textual through uv.

With --watch the table is shown full-screen and refreshed every few seconds.
Rows scroll under a pinned column header; a refresh keeps the scroll position
and the highlighted job. When the table is wider than the pane, NAME and
REASON are cut short first, and what still doesn't fit scrolls sideways.
"""

import asyncio
import collections
import os
import socket
import subprocess
import sys
import time

from rich.console import Console
from rich.table import Table
from rich.text import Text
from textual.app import App, ComposeResult
from textual.binding import Binding
from textual.widgets import DataTable, Static

# squeue -O fields and their column names. Each field is ended by '|' so
# values never run into each other, and the header is ours, so a -h from the
# caller changes nothing.
FIELDS = {
    "JobID": "JOBID",
    "Partition": "PARTITION",
    "Name": "NAME",
    "UserName": "USER",
    "QOS": "QOS",
    "TimeUsed": "TIME",
    "TimeLeft": "TIME_LEFT",
    "NumCPUs": "CPUS",
    "tres-per-job": "TRES_PER_JOB",
    "tres-per-node": "TRES_PER_NODE",
    "MinMemory": "MIN_MEMORY",
    "NodeList": "NODELIST",
    "State": "STATE",
    "Reason": "REASON",
}
HEADERS = list(FIELDS.values())
NAME = HEADERS.index("NAME")

# The two TRES fields are shown as one GPUS column.
COLUMNS = ["GPUS" if h == "TRES_PER_JOB" else h for h in HEADERS if h != "TRES_PER_NODE"]

STATE_COLORS = {
    "RUNNING": "green",
    "COMPLETING": "green",
    "PENDING": "cyan",
    "CONFIGURING": "yellow",
    "SUSPENDED": "yellow",
    "COMPLETED": "white",
}

DEFAULT_INTERVAL = 2.0


class SqueueError(Exception):
    def __init__(self, message, code):
        super().__init__(message)
        self.code = code


def read_squeue(args):
    """Rows of the queue as dicts keyed by HEADERS, and what squeue printed to
    stderr (it warns there, e.g. about an unknown user, and still exits 0)."""
    fmt = ",".join(f"{field}:|" for field in FIELDS)
    result = subprocess.run(
        ["squeue", *args, "--noheader", "-O", fmt], capture_output=True, text=True
    )
    if result.returncode != 0:
        raise SqueueError(result.stderr.strip() or f"squeue exited {result.returncode}", result.returncode)

    rows = []
    for line in result.stdout.splitlines():
        parts = line.rstrip("|").split("|")
        # A '|' inside a job name splits it; put the name back together.
        extra = len(parts) - len(HEADERS)
        if extra > 0:
            parts[NAME:NAME + extra + 1] = ["|".join(parts[NAME:NAME + extra + 1])]
        rows.append(dict(zip(HEADERS, parts)))
    return rows, result.stderr.strip()


def gpus(row):
    # A job asks for GPUs either per job or per node; show whichever is set.
    tres = row["TRES_PER_JOB"]
    if tres == "N/A":
        tres = row["TRES_PER_NODE"]
    if tres == "N/A":
        return ""
    return tres.replace("gres/gpu:", "").replace("gres:gpu:", "")


def cells(row, user):
    """One Text per column of COLUMNS: the state colored, the user's own jobs
    in bold. Text, not markup strings, so a job name like "run[1]" prints as
    it is."""
    values = dict(row, GPUS=gpus(row))
    if values["REASON"] == "None":
        values["REASON"] = ""
    bold = "bold" if row["USER"] == user else ""
    out = [Text(values[c], style=bold) for c in COLUMNS]
    state = row["STATE"]
    out[COLUMNS.index("STATE")].stylize(STATE_COLORS.get(state, "bright_red"))
    return out


def summary(rows):
    counts = collections.Counter(row["STATE"] for row in rows)
    if not counts:
        return "no jobs"
    return ", ".join(f"{n} {state.lower()}" for state, n in counts.most_common())


def parse_args(argv):
    """Split psqueue's own --watch and --interval off the squeue arguments."""
    watch, interval, rest = False, None, []
    it = iter(argv)
    for arg in it:
        if arg == "--watch":
            watch = True
        elif arg == "--interval":
            interval = next(it, None)
            if interval is None:
                sys.exit("psqueue: --interval needs a number of seconds")
        elif arg.startswith("--interval="):
            interval = arg.split("=", 1)[1]
        else:
            rest.append(arg)

    if interval is None:
        return watch, DEFAULT_INTERVAL, rest
    if not watch:
        sys.exit("psqueue: --interval only goes with --watch")
    try:
        seconds = float(interval)
    except ValueError:
        seconds = 0
    if not seconds > 0:
        sys.exit(f"psqueue: invalid interval: {interval}")
    return watch, seconds, rest


# Columns cut short, in this order, when the table is wider than the pane,
# and the width none of them goes below.
SHRINKABLE = ["NAME", "REASON"]
MIN_WIDTH = 10

# DataTable pads each cell by one column on either side, and the vertical
# scrollbar takes two.
CELL_PADDING = 1
SCROLLBAR = 2


def fit_widths(natural, room):
    """Column widths that fit in room, shrinking SHRINKABLE columns, widest
    first, but none below MIN_WIDTH (or its natural width, if smaller)."""
    widths = dict(natural)
    excess = sum(widths.values()) + 2 * CELL_PADDING * len(widths) - room
    while excess > 0:
        candidates = [c for c in SHRINKABLE if widths[c] > MIN_WIDTH]
        if not candidates:
            break
        widest = max(candidates, key=lambda c: widths[c])
        widths[widest] -= 1
        excess -= 1
    return widths


class QueueApp(App):
    CSS = """
    Screen { layout: vertical; }
    #bar, #status { height: 1; background: $panel; }
    #bar { color: $warning; text-style: bold; }
    DataTable { height: 1fr; }
    """
    BINDINGS = [
        Binding("q", "quit", "quit"),
        Binding("r", "refresh_now", "refresh"),
        Binding("j", "cursor('down')", show=False),
        Binding("k", "cursor('up')", show=False),
        Binding("h", "pan('left')", show=False),
        Binding("l", "pan('right')", show=False),
        Binding("g", "jump('top')", show=False),
        Binding("G", "jump('bottom')", show=False),
    ]

    def __init__(self, args, interval):
        super().__init__()
        self.args = args
        self.interval = interval
        self.user = os.getenv("USER")
        self.host = socket.gethostname().split(".")[0]
        self.title_text = " ".join(["squeue", *args])
        self.rows = []
        self.clock = ""
        self.error = ""
        self.loading = False
        self.table = None  # set on mount; the first Resize comes before that
        self.width = 80  # of the screen, kept current by on_resize

    def compose(self) -> ComposeResult:
        yield Static(id="bar")
        yield DataTable(cursor_type="row", cell_padding=CELL_PADDING)
        yield Static(id="status")

    def on_mount(self):
        self.table = self.query_one(DataTable)
        self.table.focus()
        self.draw_bar()
        self.set_interval(self.interval, self.load)
        self.call_later(self.load)

    async def load(self):
        if self.loading:  # squeue is slower than the interval; skip a beat
            return
        self.loading = True
        try:
            self.rows, self.error = await asyncio.to_thread(read_squeue, self.args)
        except SqueueError as e:
            self.error = str(e)  # keep showing the last table under the error
        finally:
            self.loading = False
        self.clock = time.strftime("%H:%M:%S")
        self.draw_bar()
        self.draw_table()

    def on_resize(self, event):
        self.width = event.size.width
        if self.table is None:
            return
        self.draw_bar()
        self.draw_table()

    def draw_bar(self):
        left = f"Every {self.interval:g}s: {self.title_text}"
        right = f"{self.host}  {self.clock}" if self.clock else self.host
        pad = max(1, self.width - len(left) - len(right))
        self.query_one("#bar", Static).update(Text(left + " " * pad + right))

        status = Text(f" {summary(self.rows)}", style="bold")
        if self.error:
            status.append(f"  {self.error.splitlines()[0]}", style="red")
        status.append("   q quit  r refresh  j/k g/G h/l move", style="dim")
        self.query_one("#status", Static).update(status)

    def draw_table(self):
        table = self.table
        # Remember which job is highlighted and how far down the view is.
        key = None
        if table.row_count:
            key = table.coordinate_to_cell_key(table.cursor_coordinate).row_key.value
        scroll_x, scroll_y = table.scroll_x, table.scroll_y

        rendered = [cells(row, self.user) for row in self.rows]
        natural = {
            c: max([len(c), *(r[i].cell_len for r in rendered)]) for i, c in enumerate(COLUMNS)
        }
        # The table spans the screen. Its own size, and the app's, only catch
        # up after a resize, so use the width the Resize event carried.
        widths = fit_widths(natural, self.width - SCROLLBAR)

        table.clear(columns=True)
        for c in COLUMNS:
            table.add_column(c, width=widths[c], key=c)
        for row, texts in zip(self.rows, rendered):
            for i, c in enumerate(COLUMNS):
                if texts[i].cell_len > widths[c]:
                    texts[i].truncate(widths[c], overflow="ellipsis")
            table.add_row(*texts, key=row["JOBID"])

        jobs = [row["JOBID"] for row in self.rows]
        if key in jobs:
            table.move_cursor(row=jobs.index(key), scroll=False)
        table.scroll_to(scroll_x, scroll_y, animate=False)

    async def action_refresh_now(self):
        await self.load()

    def action_cursor(self, direction):
        getattr(self.table, f"action_cursor_{direction}")()

    def action_pan(self, direction):
        # Scroll sideways a whole column at a time.
        edges, x = [], 0
        for column in self.table.columns.values():
            edges.append(x)
            x += column.get_render_width(self.table)
        now = round(self.table.scroll_x)
        if direction == "right":
            target = next((e for e in edges if e > now), now)
        else:
            target = max((e for e in edges if e < now), default=0)
        self.table.scroll_to(x=target, animate=False)

    def action_jump(self, where):
        self.table.move_cursor(row=0 if where == "top" else self.table.row_count - 1)



def main():
    watch, interval, args = parse_args(sys.argv[1:])
    if watch:
        QueueApp(args, interval).run()
        return

    try:
        rows, warning = read_squeue(args)
    except SqueueError as e:
        print(e, file=sys.stderr)
        sys.exit(e.code)
    if warning:
        print(warning, file=sys.stderr)

    table = Table(title=" ".join(["squeue", *args]), caption=summary(rows), show_header=True)
    for column in COLUMNS:
        table.add_column(column, no_wrap=True)

    user = os.getenv("USER")
    for row in rows:
        table.add_row(*cells(row, user))

    Console().print(table)


if __name__ == "__main__":
    main()
