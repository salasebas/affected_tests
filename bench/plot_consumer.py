# /// script
# requires-python = ">=3.14"
# dependencies = ["matplotlib>=3.10.7"]
# ///

import argparse
import json
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt


@dataclass(frozen=True)
class Measurement:
    label: str
    full_seconds: float
    targeted_seconds: float


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Plot the five ordinary consumer-pilot changes."
    )
    parser.add_argument(
        "snapshot", type=Path, nargs="?", default=Path("bench/results.json")
    )
    parser.add_argument(
        "output", type=Path, nargs="?", default=Path("bench/consumer-times.png")
    )
    args = parser.parse_args()
    payload: dict[str, Any] = json.loads(args.snapshot.read_text())
    pilot = payload["consumer_pilot"]
    if not pilot["complete"]:
        parser.error("A complete five-case pilot is required.")
    labels = {
        "isolated-source": "Isolated source",
        "shared-helper": "Shared helper",
        "test-only": "Tests only",
        "global-input": "Global input",
        "widely-shared-source": "Widely shared source",
    }
    measurements = [
        Measurement(
            label=f"{labels[row['id']]}\nFlutter {row['sdk']}",
            full_seconds=row["full_test_ms"] / 1000,
            targeted_seconds=row["selected_workflow_ms"] / 1000,
        )
        for row in pilot["cases"]
        if row["id"] in labels
    ]
    if len(measurements) != len(labels):
        parser.error("Expected all five ordinary changes.")
    positions = list(range(len(measurements)))
    figure, axes = plt.subplots(figsize=(9.2, 4.8), layout="constrained")
    full = axes.barh(
        [position - 0.18 for position in positions],
        [item.full_seconds for item in measurements],
        height=0.32,
        label="Complete suite",
        color="#a6b0bc",
    )
    targeted = axes.barh(
        [position + 0.18 for position in positions],
        [item.targeted_seconds for item in measurements],
        height=0.32,
        label="Selector + executed tests",
        color="#2864b3",
    )
    axes.bar_label(full, fmt="%.1f s", padding=4, fontsize=8)
    axes.bar_label(targeted, fmt="%.1f s", padding=4, fontsize=8)
    axes.set_yticks(positions, [item.label for item in measurements], fontsize=9)
    axes.invert_yaxis()
    axes.set_xlabel("Elapsed seconds, excluding preparation and baseline warm-up")
    axes.set_title(
        "AppFlowy Editor: one paired observation per change", loc="left", pad=18
    )
    axes.legend(loc="lower right", frameon=False, fontsize=9)
    axes.spines[["top", "right", "left"]].set_visible(False)
    axes.set_axisbelow(True)
    axes.xaxis.grid(True, alpha=0.15)
    axes.set_xlim(
        right=max(
            max(item.full_seconds, item.targeted_seconds) for item in measurements
        )
        * 1.18
    )
    figure.savefig(args.output, dpi=170)
    plt.close(figure)


if __name__ == "__main__":
    main()
