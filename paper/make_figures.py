"""
make_figures.py - Draw the figures of the paper in column width
===============================================================
The numbers are read from the tables in docs/, as in software/plot_results.py.

Run from the repository root:   python3 paper/make_figures.py
Writes paper/figures/*.pdf.
"""

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'software'))

import matplotlib.pyplot as plt                                    # noqa: E402
from matplotlib.patches import FancyBboxPatch                      # noqa: E402
from plot_results import BLUE, DARK, GREY, ORANGE, cycle_axis, number, table   # noqa: E402

OUT = Path(__file__).resolve().parent / 'figures'
plt.rcParams.update({'font.size': 8, 'axes.titlesize': 8, 'axes.labelsize': 8, 'legend.fontsize': 7,
                     'xtick.labelsize': 7, 'ytick.labelsize': 7, 'pdf.fonttype': 42,
                     'font.family': 'serif', 'font.serif': ['STIXGeneral'], 'mathtext.fontset': 'stix',
                     'lines.markersize': 4, 'axes.linewidth': 0.6})
WIDTH = 3.45


def draw_system():
    """The co-processor and the path of one input through it."""
    fig, ax = plt.subplots(figsize=(WIDTH, 1.75))
    ax.set(xlim=(0, 100), ylim=(0, 50))
    ax.axis('off')

    def box(x, y, w, h, text, color=DARK, fill='white'):
        ax.add_patch(FancyBboxPatch((x, y), w, h, boxstyle='round,pad=0,rounding_size=1.2',
                                    ec=color, fc=fill, lw=0.9))
        ax.text(x + w / 2, y + h / 2, text, ha='center', va='center', color=color)

    def arrow(start, end, color=DARK, style='-|>'):
        ax.annotate('', end, start, arrowprops=dict(arrowstyle=style, color=color, lw=0.9,
                                                    shrinkA=0, shrinkB=0, mutation_scale=7))

    ax.add_patch(FancyBboxPatch((25, 1), 74, 48, boxstyle='round,pad=0,rounding_size=1.2',
                                ec=GREY, fc='#F6F6F6', lw=0.8))
    ax.text(27, 45, 'co-processor', color=DARK, va='center')
    box(1, 30, 18, 12, 'PicoRV32')
    box(1, 6, 18, 12, 'RAM')
    box(28, 6, 17, 12, 'image\nloader')
    box(28, 26, 17, 12, 'nonzero\ninputs')
    box(52, 26, 19, 12, 'column\npointers')
    box(78, 26, 19, 12, 'multiply,\naccumulate')
    box(52, 6, 19, 12, 'budget\ncheck', BLUE, '#EAF1FA')
    box(78, 6, 19, 12, 'ReLU, shift,\nargmax')
    arrow((19, 36), (25, 36), style='<|-|>')
    arrow((10, 30), (10, 18), style='<|-|>')
    arrow((19, 12), (28, 12))
    arrow((36.5, 18), (36.5, 26))
    arrow((45, 32), (52, 32))
    arrow((71, 32), (78, 32))
    arrow((87.5, 26), (87.5, 18))
    arrow((61.5, 26), (61.5, 18), BLUE)
    arrow((52, 15), (45, 26), BLUE)
    ax.text(46.2, 21.5, 'stop', color=BLUE, fontsize=7, ha='right', va='center')
    return fig


def draw_budget():
    """Accuracy against the guaranteed worst case, one line per pruning level."""
    data = {}
    for pruned, limit, acc, _ in table('budget_pareto.md', '| fc1 pruned | budget = '):
        data.setdefault(pruned.replace(' ', ''), []).append(
            (number(limit), number(acc), limit.startswith('none')))
    style = {'80%': (GREY, 's', '-'), '85%': (GREY, '^', '--'),
             '90%': (BLUE, 'o', '-'), '95%': (ORANGE, 'D', '-.')}
    fig, ax = plt.subplots(figsize=(WIDTH, 2.2))
    for name, points in data.items():
        color, marker, dash = style[name]
        cut = sorted(p for p in points if not p[2] and p[0] >= 600)
        free = [p for p in points if p[2]][0]
        ax.plot([p[0] for p in cut], [p[1] for p in cut], dash, color=color, marker=marker,
                lw=1.6 if color == BLUE else 1.0, label=f'{name} pruned')
        ax.plot([cut[-1][0], free[0]], [cut[-1][1], free[1]], ':', color=color, lw=0.9)
        ax.plot(free[0], free[1], marker, mfc='white', mec=color, mew=1.0, ms=5)
    ax.plot([], [], 'o', mfc='white', mec=DARK, mew=1.0, ms=5, label='no budget')
    cycle_axis(ax, (600, 1000, 1700, 3000, 5500, 10000))
    ax.set_ylim(87.4, 98.2)
    ax.set_xlabel('Guaranteed worst case of layer 1 (clock cycles)')
    ax.set_ylabel('Test accuracy (%)')
    ax.legend(loc='lower right')
    return fig


def draw_order():
    """Three input orders with a pixel limit and with a cycle limit."""
    rows = table('order_study.md', '| Limit counted in |')
    limits = (1000, 1300, 1700, 2200)
    style = {'raster': ('raster', GREY, '^', '--'),
             'brightest first, sorted per image': ('brightest first', ORANGE, 'D', '-.'),
             'most useful first': ('most useful first (ours)', BLUE, 'o', '-')}
    fig, axes = plt.subplots(1, 2, figsize=(WIDTH, 2.15), sharey=True)
    for ax, unit, title in zip(axes, ('nonzero pixels', 'cycles'),
                               ('(a) pixel limit', '(b) cycle limit')):
        for key, (label, color, marker, dash) in style.items():
            row = next(r for r in rows if r[:3] == [unit, key, 'yes'])
            ax.plot(limits, [number(v) for v in row[3:7]], dash, color=color, marker=marker,
                    ms=6 if color == ORANGE else 4, lw=1.6 if color == BLUE else 1.0, label=label)
        cycle_axis(ax, limits)
        ax.margins(x=0.1)
        ax.set_title(title)
        ax.set_xlabel('Worst case (cycles)')
    axes[0].set_ylabel('Test accuracy (%)')
    axes[0].set_ylim(59, 100)
    fig.legend(*axes[0].get_legend_handles_labels(), loc='outside lower center', ncols=3,
               columnspacing=1.0, handlelength=2.2)
    return fig


FIGURES = {'system.pdf': draw_system, 'budget.pdf': draw_budget, 'order.pdf': draw_order}

if __name__ == '__main__':
    OUT.mkdir(exist_ok=True)
    for file_name, draw in FIGURES.items():
        draw().savefig(OUT / file_name)
        print(f'written: {OUT / file_name}')
