# Related work

What earlier papers already do, and what is left that this project adds. The
search was done in December 2026 (web, arXiv, OpenAlex, SciSpace and Consensus), so
a paper can still be missing. Papers marked "(not read in full)" were checked from
their abstract or from excerpts only.

## Summary

None of the single ideas in RV-SparseMAC is new. Skipping zero weights and zero
activations, doing the useful inputs first, limiting the number of inputs so that
the run time is fixed, and padding the run time have all been published before. What the search did not find
is one design that has all of these together:

- a limit counted in **cycles**, checked by the hardware for every single input,
  on an engine that skips zeros in the weights and in the activations, where every
  input costs a different number of cycles;
- one fixed, importance-based input order, so no sorting in hardware, and a model fine-tuned for being cut at
  that limit, so that the limit costs little accuracy;
- a constant-time mode on top of the limit, so the padding goes up to the budget
  and not up to the slowest possible input;
- all of it in open RTL behind custom instructions of a very small RISC-V core.

## Comparison

| Work | Skips zero weights / activations | Limit on the work per input | What is computed first | Same run time for every input | Platform |
|---|---|---|---|---|---|
| [EIE, Han 2016](https://doi.org/10.1109/ISCA.2016.30) (not read in full) | yes / yes | not found | - | not found | ASIC design |
| [Sabih 2025](https://doi.org/10.48550/arXiv.2504.19659) | yes / no | no | - | not discussed | VexRiscv, Artix-7 |
| [Incomplete dot products, McDanel 2017](https://doi.org/10.1109/ICMLA.2017.0-160) | no / no | percentage of the channels | most important channels, learned in training | not discussed | software, cost calculated |
| [CLAMP, Neth 2025](https://doi.org/10.48550/arXiv.2507.07885) | small products are skipped | MAC budget, met on average only | - | no | software on an MSP430 |
| [SparsePixels, Tsoi 2026](https://doi.org/10.1088/2632-2153/ae9fb5) | no / yes | fixed number of active pixels | pixels in raster order | yes | HLS, large AMD FPGA |
| [PeakEngine, Jelcicova 2024](https://doi.org/10.1109/TVLSI.2023.3300910) | not mentioned / keeps the K largest changes | fixed number K per time step, set in a register | largest changes of each input, found with a heap | yes | ASIC, 22 nm |
| [SLO-NNs, Mendoza 2022](https://doi.org/10.48550/arXiv.2204.08400) | no / yes | share of the neurons, chosen from latency profiles | neurons expected to be largest | no | software on Xeon CPUs |
| [FeatureBleed, Asher 2026](https://doi.org/10.1109/LCA.2026.3666823) | measures existing CPUs and a GPU | no | - | padding to the slowest case, in software | Intel AVX and AMX, NVIDIA A100 |
| **RV-SparseMAC** | yes / yes | cycle budget for layer 1, checked in hardware | most useful inputs, fixed order from the weights | yes, padding to budget + 801 cycles | PicoRV32, ECP5 and Artix-7 (not yet run on a board) |

## The closest papers

Two accelerators already fix the run time by limiting the work.

**SparsePixels** is the closest one for images. It keeps at most a fixed number of nonzero
pixels, ignores the rest and always runs for the full number, so its run time
does not depend on the image. That is the same basic idea as the budget here.
The differences:

- The pixels are kept in raster order, from the top left. Here the order comes
  from the weights, most useful inputs first.
- The limit is a number of pixels, which fits its dense weights. With pruned
  weights every pixel costs a different number of cycles, so here the limit is
  counted in cycles.
- The limit is fixed when the design is synthesized. Here the CPU sets it with
  `SMAC.CFG`, and can switch it off.
- It is written for sub-microsecond physics triggers on a large FPGA and does not
  mention timing leaks. This project is a small co-processor that does one MAC
  per cycle.

**PeakEngine** is an ASIC design for hearing aids. In every time step it keeps the K inputs
and hidden values that changed most, and because K is constant the run time is
constant. An earlier paper describes [the heap that finds
them](https://doi.org/10.1109/ISCAS46773.2023.10181440) (not read in full). So
keeping the most important inputs for a guaranteed run time is not new. The
differences:

- It chooses the values again for every input, which needs a heap in hardware. Here
  one order is computed from the weights before the network is used.
- The limit is a number of values, not of cycles. Skipping zero weights is not
  mentioned.
- The paper does not retrain the network for the cut. Here the model is fine-tuned for it.
- It is made for recurrent networks that process sound. Timing leaks are not mentioned.

Its limit K can be changed at run time, so a limit that the CPU can set is not
new either.

The published accuracies cannot be compared: the networks and the data are
different. The rules can be tried on the network of this project, though. All rows
have the same guaranteed worst case of 1,000 layer-1 cycles and the same amount of
fine-tuning ([order_study.md](order_study.md)):

| Limit | Order | Accuracy |
|---|---|---|
| fixed number of pixels | raster (the rule of SparsePixels) | 61.67% |
| fixed number of pixels | brightest first, sorted per image (like PeakEngine) | 80.88% |
| fixed number of pixels | most useful first, one fixed order | 87.24% |
| cycles | raster | 84.83% |
| cycles | brightest first, sorted per image | 94.85% |
| cycles | most useful first, one fixed order (this project) | 95.37% |

![Accuracy of three input orders with a pixel limit and with a cycle limit](images/order_limit.png)

*Mean of three seeds, all models fine-tuned with their own cut.*

Two things follow. Counting cycles instead of pixels helps with every order. And with
a cycle limit the fixed order does as well as sorting every image: it is 0.5 points
better at 1,000 cycles and within 0.11 points at the three larger budgets, without
a sorter. This says nothing against the two designs on their own networks. Where all
inputs cost the same number of cycles, a limit on their number wastes nothing.

(For SparsePixels the preprint, [arXiv
2512.06208](https://doi.org/10.48550/arXiv.2512.06208), was read, not the journal
version. The same holds for FeatureBleed, [arXiv
2602.18304](https://doi.org/10.48550/arXiv.2602.18304). PeakEngine was read as a
chapter of the first author's [PhD
thesis](https://backend.orbit.dtu.dk/ws/files/332718549/Zuzana_Jelcicova.pdf).)

**FeatureBleed** shows that zero skipping leaks private attributes through the
run time on real processors. It proposes to hold back every answer until the
worst-case time has passed. The constant-time mode here is that same defence, done
in hardware. The new part is the combination with the budget: for the 90% pruned
model the all-255 image takes 5,898 cycles without a budget, so plain padding would
have to go at least that high, while budget plus padding needs 1,801 cycles for
every image. The price is 0.29 points of accuracy against an equally trained model
without a budget ([dense_baseline.md](dense_baseline.md)). A follow-up, [SparseBleed](https://doi.org/10.48550/arXiv.2610.38110) (not read in full),
reports the same kind of leak and the same padding defence.

**SparseLeakyNets** ([Maji 2024](https://doi.org/10.1109/LCA.2024.3397730), not read
in full) guesses the class that a network predicts from the run time of
zero-skipping hardware models, also on MNIST, and reports high accuracy. So the leak
itself is known. The measurement in [budget_study.md](budget_study.md) uses only one
number per image, the layer-1 cycle count, and guesses 22.8% of the digits. It shows
that the leak is there and that the constant-time mode closes it, but it is not the
strongest possible attack.

**CLAMP** takes a MAC budget as an input and learns thresholds to meet it. The
authors say that the budget holds on average and not for each inference, and name a
limit per input as a possible extension. The budget here is a limit per input.

**Incomplete dot products** already trains a network whose channels are ordered
by importance, so that the last ones can be left out. The input order and the
budget-aware fine-tuning here follow the same principle. There the user picks a
fixed percentage; here the number of inputs used depends on how many cycles each
nonzero input costs.

## Background

- *Zero-skipping accelerators.* EIE stores the weights by column and skips zero
  activations, which is the same data flow as `sparse_mlp_zs.v` with one
  processing element. [SCNN, Parashar 2017](https://doi.org/10.1145/3079856.3080254)
  (not read in full) does it for convolutions. The engine itself is therefore not a
  contribution of this project.
- *Attacks on the run time.* [Sponge examples, Shumailov
  2020](https://doi.org/10.48550/arXiv.2006.03463) (not read in full) and [sparsity
  attacks, Krithivasan 2020](https://doi.org/10.48550/arXiv.2006.08020) (not read in
  full) build inputs that make inference slower or more expensive. A hard budget
  limits what such an input can do to the run time of the accelerator.
- *Timing leaks on small devices.* [Leaky Nets, Maji
  2021](https://doi.org/10.1109/JIOT.2021.3061314) (not read in full) recovers
  weights and inputs from the timing of networks on microcontrollers.
- *Accelerators behind PicoRV32.* Several projects connect a neural-network
  accelerator to PicoRV32, some through the same co-processor interface, for example
  [an ECG classifier from 2026](https://www.mdpi.com/1424-8220/26/23/7731) (not read
  in full). The connection is not a contribution either.

## What is still missing for a fair comparison

- Larger networks and other data than MNIST and Fashion-MNIST.
- A measurement on a real board.
