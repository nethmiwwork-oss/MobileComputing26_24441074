"""Turns the CSV from the Experiments screen into the tables and graphs of
section 9 of the project report.

Usage:  python analyze.py results.csv
Output: output/tables.md, output/*.png
"""

import sys
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import pandas as pd

INK, MUTED, GRID = "#191919", "#666666", "#e4e4e4"
# Fixed colour for each network, so it never changes between graphs.
COLORS = {"Wi-Fi": "#257de0", "Mobile data": "#f47230", "Ethernet": "#00b894"}
SCENARIOS = [
    "Normal connectivity",
    "No connectivity",
    "Reconnection and synchronization",
]


def markdown(rows: list[list[str]]) -> str:
    head, *body = rows
    lines = [head, ["---"] * len(head), *body]
    return "\n".join("| " + " | ".join(line) + " |" for line in lines) + "\n"


def trial_table(data: pd.DataFrame, key: str, title: str) -> str:
    """One row for each value of `key`, one column for each trial."""
    trials = data.pivot_table(index=key, columns="trial", values="time_ms")
    rows = [[title, *(f"Trial {t}" for t in trials.columns), "Average", "Std. dev."]]
    for name, values in trials.iterrows():
        cells = ["" if pd.isna(v) else f"{v:.0f}" for v in values]
        deviation = values.std()
        rows.append(
            [
                str(name),
                *cells,
                f"{values.mean():.0f}",
                "" if pd.isna(deviation) else f"{deviation:.0f}",
            ]
        )
    return markdown(rows)


def new_figure(title: str, ylabel: str):
    fig, ax = plt.subplots(figsize=(7, 4.2), layout="constrained")
    ax.set_title(title, loc="left", color=INK, fontsize=13, pad=14)
    ax.set_ylabel(ylabel, color=MUTED)
    ax.spines[["top", "right", "left"]].set_visible(False)
    ax.spines["bottom"].set_color(MUTED)
    ax.grid(axis="y", color=GRID, linewidth=0.8)
    ax.set_axisbelow(True)
    ax.tick_params(colors=MUTED, length=0)
    return fig, ax


def plot_sync(data: pd.DataFrame, path: Path) -> None:
    fig, ax = new_figure(
        "Synchronization time by number of pending records", "Milliseconds"
    )
    networks = data["condition"].unique()
    for network in networks:
        rows = data[data["condition"] == network]
        color = COLORS.get(network, MUTED)
        mean = rows.groupby("records")["time_ms"].mean()
        ax.scatter(rows["records"], rows["time_ms"], s=18, color=color, alpha=0.4)
        ax.plot(mean.index, mean, color=color, linewidth=2, marker="o",
                markersize=8, label=f"{network} (average)")
        ax.annotate(f"{mean.iloc[-1]:.0f} ms", (mean.index[-1], mean.iloc[-1]),
                    xytext=(8, 0), textcoords="offset points",
                    va="center", color=INK)
    ax.set_xticks(sorted(data["records"].unique()))
    ax.set_xlabel("Pending records (small dots are single trials)", color=MUTED)
    ax.set_ylim(bottom=0)
    ax.margins(x=0.12)
    if len(networks) > 1:
        ax.legend(frameon=False, labelcolor=INK, loc="upper left")
    fig.savefig(path, dpi=200)
    plt.close(fig)


def plot_latency(data: pd.DataFrame, path: Path) -> None:
    fig, ax = new_figure("Average network response latency", "Milliseconds")
    mean = data.groupby("condition", sort=False)["time_ms"].mean()
    colors = [COLORS.get(name, MUTED) for name in mean.index]
    bars = ax.bar(mean.index, mean, width=0.45, color=colors)
    ax.bar_label(bars, fmt="%.0f ms", padding=4, color=INK)
    for x, name in enumerate(mean.index):
        trials = data[data["condition"] == name]["time_ms"]
        ax.scatter([x + 0.3] * len(trials), trials, s=18, color=MUTED, zorder=3)
    ax.set_xlabel("Dots beside each bar are single trials", color=MUTED)
    ax.set_xlim(-0.8, len(mean) - 0.2)
    ax.margins(y=0.15)
    fig.savefig(path, dpi=200)
    plt.close(fig)


def reliability_table(data: pd.DataFrame) -> str:
    rows = [["Test scenario", "Attempts", "Successful records retained",
             "Missing", "Duplicates", "Reliability"]]
    totals = data.groupby("condition")[["records", "retained", "duplicates"]].sum()
    for name in SCENARIOS:
        if name not in totals.index:
            continue
        attempts, retained, duplicates = totals.loc[name]
        rows.append([name, str(attempts), str(retained), str(attempts - retained),
                     str(duplicates), f"{100 * retained / attempts:.1f}%"])
    return markdown(rows)


def main() -> None:
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    data = pd.read_csv(sys.argv[1])
    output = Path(__file__).parent / "output"
    output.mkdir(exist_ok=True)
    parts = []

    sync = data[data["experiment"] == "sync_time"]
    if not sync.empty:
        for network, rows in sync.groupby("condition", sort=False):
            parts.append(f"## 9.1 Synchronization time, {network} (ms)\n\n"
                         + trial_table(rows, "records", "Number of records"))
        plot_sync(sync, output / "sync_time.png")

    latency = data[data["experiment"] == "latency"]
    if not latency.empty:
        parts.append("## 9.2 Network response latency (ms)\n\n"
                     + trial_table(latency, "condition", "Network condition"))
        plot_latency(latency, output / "latency.png")

    reliability = data[data["experiment"] == "reliability"]
    if not reliability.empty:
        parts.append("## 9.3 Offline reliability\n\n" + reliability_table(reliability))

    if not parts:
        sys.exit("The CSV holds no measurements.")
    (output / "tables.md").write_text("\n".join(parts), encoding="utf-8")
    print(f"Saved {len(parts)} table(s) and the graphs in {output}")


if __name__ == "__main__":
    main()
