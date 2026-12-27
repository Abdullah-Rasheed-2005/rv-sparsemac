# Paper

Draft of a four-page paper in the IEEE conference format: [rv-sparsemac.pdf](rv-sparsemac.pdf).
It has not been submitted or reviewed.

| File | Content |
|---|---|
| `rv-sparsemac.tex` | the text |
| `refs.bib` | references |
| `make_figures.py` | draws `figures/` from the tables in [docs/](../docs) |

Build the PDF (needs the IEEEtran class):

```bash
sudo apt install latexmk texlive-latex-extra texlive-publishers
cd paper && latexmk -pdf rv-sparsemac.tex
```

Every number in the text comes from a file in docs/. When one of them changes, the text
has to be changed by hand.
