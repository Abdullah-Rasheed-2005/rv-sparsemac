# Related work

What earlier papers already do, and what is left that this project adds. The
search was done in December 2026 (web and arXiv, not a full database search), so
a paper can be missing. Papers marked "(not read in full)" were checked from
their abstract or from excerpts only.

## Summary

None of the single ideas in RV-SparseMAC is new. Skipping zero weights and zero
activations, doing the useful inputs first, limiting the number of inputs and
padding the run time have all been published before. What the search did not find
is one design that has all of these together:

- a limit counted in **cycles**, checked by the hardware for every single input,
  on an engine that skips zeros in the weights and in the activations;
- a fixed, importance-based input order and a model fine-tuned for being cut at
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
| [FeatureBleed, Asher 2026](https://doi.org/10.48550/arXiv.2602.18304) | measures existing CPUs and a GPU | no | - | padding to the slowest case, in software | Intel AVX and AMX, NVIDIA A100 |
| **RV-SparseMAC** | yes / yes | cycle budget for layer 1, checked in hardware | most useful inputs, fixed order from the weights | yes, padding to budget + 801 cycles | PicoRV32, ECP5 and Artix-7 (not yet run on a board) |

## The closest papers

**SparsePixels** is the closest one. It keeps at most a fixed number of nonzero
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

The accuracies cannot be compared directly: SparsePixels uses convolutional
networks and a version of MNIST that was made sparser on purpose. Its rule can be
tried on the network of this project, though. With the same guaranteed worst case
of 1,000 layer-1 cycles and the same amount of fine-tuning
([order_study.md](order_study.md)):

| Rule | Accuracy |
|---|---|
| fixed number of pixels, raster order | 61.67% |
| fixed number of pixels, most useful first | 87.24% |
| cycle limit, raster order | 84.83% |
| cycle limit, most useful first (this project) | 95.37% |

So both differences matter, the order and counting cycles. This says nothing
against SparsePixels on its own networks: its weights are not pruned, so every
pixel costs the same there and a pixel limit wastes nothing.

(The preprint, [arXiv 2512.06208](https://doi.org/10.48550/arXiv.2512.06208), was read
for this comparison, not the journal version.)

**FeatureBleed** shows that zero skipping leaks private attributes through the
run time on real processors. It proposes to hold back every answer until the
worst-case time has passed. The constant-time mode here is that same defence, done
in hardware. The new part is the combination with the budget: for the 90% pruned
model the all-255 image takes 5,898 cycles without a budget, so plain padding would
have to go at least that high, while budget plus padding needs 1,801 cycles for
every image. The price is 0.04 points of accuracy. A follow-up,
[SparseBleed](https://doi.org/10.48550/arXiv.2610.38110) (not read in full),
reports the same kind of leak and the same padding defence.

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
  2021](https://doi.org/10.48550/arXiv.2103.14739) (not read in full) recovers
  weights and inputs from the timing of networks on microcontrollers.
- *Accelerators behind PicoRV32.* Several projects connect a neural-network
  accelerator to PicoRV32, some through the same co-processor interface, for example
  [an ECG classifier from 2026](https://www.mdpi.com/1424-8220/26/23/7731) (not read
  in full). The connection is not a contribution either.

## What is still missing for a fair comparison

- Larger networks and other data than MNIST and Fashion-MNIST.
- A measurement on a real board.
