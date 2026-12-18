---
layout: page
title: Multi-GPU DNS Code for Turbulence
description: A double-precision CUDA pseudo-spectral solver that runs 4096³ isotropic turbulence on 64 GH200 GPUs at 5.7 s per step.
img: assets/img/projects/gpu_dns.jpg
importance: 1.5
category: research
---

Our group's decaying-turbulence studies run on a CPU Fortran DNS code, including an 8192³
simulation at TACC. To reach higher Reynolds numbers on today's GPU systems, I'm building a
multi-node GPU code that reproduces its numerics exactly, with 8192³ as the target.

It is a CUDA C++17 Fourier pseudo-spectral solver for incompressible, homogeneous isotropic
turbulence in a triply periodic box, in **double precision (FP64) throughout**, communication
included.

- **4096³ (69 billion grid points) in 5.69 s per time step** on 16 NCSA DeltaAI nodes
  (64 NVIDIA GH200 GPUs), about 1.2 × 10¹⁰ grid points per second.
- **35% faster** than the same code with its communication optimizations switched off, with
  identical results.
- **Up to 256 GPUs** (64 nodes) on NCSA Delta, with 83–84% strong-scaling efficiency from 8 to
  64 nodes.
- **Bit-for-bit identical** results on any GPU count and on two machines (A100 and GH200).

## Design

- **Numerics:** the same method as the CPU code. Nonlinear products are formed in physical
  space, with spherical dealiasing at k_max = √2·N/3. Time stepping is second-order Runge–Kutta
  with an exact integrating factor for viscosity, using a fixed or CFL-based time step. A Leray
  projection keeps the velocity divergence-free (relative divergence ~10⁻¹⁵).
- **Initial conditions:** random-phase turbulent fields are generated directly on the GPUs from
  a prescribed energy spectrum (Rogallo's method), matching the CPU code's initialization.
- **Distributed FFT:** slab decomposition, with each GPU holding whole planes of Fourier modes.
  Each 3-D transform is local cuFFT transforms, my own pack/unpack kernels and one global
  all-to-all, through **NCCL** or **GPU-aware MPI** (Cray MPICH), selectable at run time.
- **Memory:** every field stays on the GPU. I reduced the working set from 15 to 9 field-sized
  arrays, **39% less GPU memory** with bitwise-identical arithmetic. That is what lets 4096³
  fit on 64 GPUs (78 GB each).

Across nodes, the all-to-all exchanges take 86–97% of each step, so most of the work went into
communication.

## Cutting communication

Three changes reduce what each step sends, and none of them changes the arithmetic:

- **Compact transposes (C1):** send only the Fourier columns inside the dealiasing sphere,
  about 70% of the data.
- **Cyclic layout (C2):** on DeltaAI every GPU has its own network card, so the busiest GPU
  sets the pace. Compact transposes alone left one GPU sending 94% of a full transpose and
  gained only 3%. Dealing the Fourier planes out cyclically balances the load: 20% faster at
  2048³ on 2 nodes.
- **One fewer transform (N1):** a rearranged nonlinear term needs 4 forward FFTs per
  right-hand side instead of 5, so 14 all-to-alls per step instead of 16 (11–14% faster).

<div class="sc-page" markdown="0">
<figure class="sc-chart">
  <div class="sc-legend">
    <span><i class="sc-swatch sc-s1"></i>FFTs</span>
    <span><i class="sc-swatch sc-s2"></i>pack/unpack</span>
    <span><i class="sc-swatch sc-s3"></i>all-to-all communication</span>
    <span><i class="sc-swatch sc-s4"></i>other kernels</span>
  </div>
  <svg viewBox="0 0 640 180" role="img" aria-labelledby="c2-break-title c2-break-desc">
    <title id="c2-break-title">Where the time goes in one 4096-cubed time step, before and after the communication optimizations</title>
    <desc id="c2-break-desc">16 DeltaAI nodes, 64 GH200 GPUs. Before: 8.80 seconds per step, of which communication 8.24 seconds. After: 5.69 seconds per step, of which communication 5.04 seconds. FFTs about 0.39 seconds in both.</desc>
    <g class="sc-grid">
      <line x1="150.0" y1="18" x2="150.0" y2="140"/>
      <line x1="300.0" y1="18" x2="300.0" y2="140"/>
      <line x1="450.0" y1="18" x2="450.0" y2="140"/>
      <line x1="600.0" y1="18" x2="600.0" y2="140"/>
    </g>
    <g class="sc-axis">
      <text x="150.0" y="158" text-anchor="middle">0 s</text>
      <text x="300.0" y="158" text-anchor="middle">3 s</text>
      <text x="450.0" y="158" text-anchor="middle">6 s</text>
      <text x="600.0" y="158" text-anchor="middle">9 s</text>
      <text x="138" y="45" text-anchor="end" class="sc-group">Before</text>
      <text x="138" y="60" text-anchor="end">optimizations off</text>
      <text x="138" y="107" text-anchor="end" class="sc-group">After</text>
      <text x="138" y="122" text-anchor="end">C1 + C2 + N1</text>
      <text x="375" y="176" text-anchor="middle">time per step (s)</text>
    </g>
    <g class="sc-bars sc-stack">
      <rect class="sc-s1" x="150.0" y="30" width="19.8" height="34" rx="2"><title>Before: FFTs 395.1 ms per step</title></rect>
      <rect class="sc-s2" x="169.8" y="30" width="3.8" height="34" rx="2"><title>Before: pack/unpack 76.3 ms per step</title></rect>
      <rect class="sc-s3" x="173.6" y="30" width="412.1" height="34" rx="2"><title>Before: all-to-all communication 8,241.6 ms per step</title></rect>
      <rect class="sc-s4" x="585.7" y="30" width="6.6" height="34" rx="2"><title>Before: other kernels 132.3 ms per step</title></rect>
      <rect class="sc-s1" x="150.0" y="92" width="19.2" height="34" rx="2"><title>After: FFTs 384.2 ms per step</title></rect>
      <rect class="sc-s2" x="169.2" y="92" width="5.5" height="34" rx="2"><title>After: pack/unpack 110.5 ms per step</title></rect>
      <rect class="sc-s3" x="174.7" y="92" width="252.2" height="34" rx="2"><title>After: all-to-all communication 5,043.1 ms per step</title></rect>
      <rect class="sc-s4" x="426.9" y="92" width="9.8" height="34" rx="2"><title>After: other kernels 196.9 ms per step</title></rect>
    </g>
    <g class="sc-values">
      <text x="600.3" y="52">8.80 s</text>
      <text x="444.7" y="114">5.69 s</text>
    </g>
  </svg>
  <figcaption>One time step of a 4096³ simulation on 16 NCSA DeltaAI nodes (64 NVIDIA GH200 GPUs, FP64), measured the same day on the same nodes with Nsight Systems (rank 0, mean of steps 3–15). Communication falls from 8.24 s to 5.04 s per step; the FFTs and other kernels take under 0.7 s either way.</figcaption>
</figure>
</div>

### Speedup across versions

Each optimization is a separate code version that can be switched on or off, so its effect can
be measured directly. Together they make a 2048³ step 1.44× faster on DeltaAI, and a 1024³
step 1.57× faster on Delta:

<div class="sc-page" markdown="0">
<figure class="sc-chart">
  <div class="sc-legend">
    <span><i class="sc-swatch sc-s1"></i>Delta: 1024³, 2 nodes × 4 A100, 1 network card per node</span>
    <span><i class="sc-swatch sc-s2"></i>DeltaAI: 2048³, 2 nodes × 4 GH200, 1 network card per GPU</span>
  </div>
  <svg viewBox="0 0 640 250" role="img" aria-labelledby="c2-ver-title c2-ver-desc">
    <title id="c2-ver-title">Cumulative speedup as each communication optimization is added, on Delta and DeltaAI</title>
    <desc id="c2-ver-desc">Delta, 1024 cubed on 2 nodes: compact 1.33 times, plus four forward FFTs 1.55 times, plus cyclic layout 1.57 times. DeltaAI, 2048 cubed on 2 nodes: compact 1.03 times, plus four forward FFTs 1.15 times, plus cyclic layout 1.44 times.</desc>
    <g class="sc-grid">
      <line x1="200.0" y1="6" x2="200.0" y2="212"/>
      <line x1="305.6" y1="6" x2="305.6" y2="212"/>
      <line x1="411.1" y1="6" x2="411.1" y2="212"/>
      <line x1="516.7" y1="6" x2="516.7" y2="212"/>
    </g>
    <g class="sc-axis">
      <text x="200.0" y="230" text-anchor="middle">0×</text>
      <text x="305.6" y="230" text-anchor="middle">0.5×</text>
      <text x="411.1" y="230" text-anchor="middle">1×</text>
      <text x="516.7" y="230" text-anchor="middle">1.5×</text>
      <text x="188" y="37" text-anchor="end" class="sc-group">Baseline</text>
      <text x="188" y="87" text-anchor="end" class="sc-group">+ compact (C1)</text>
      <text x="188" y="137" text-anchor="end" class="sc-group">+ 4 forward FFTs (N1)</text>
      <text x="188" y="187" text-anchor="end" class="sc-group">+ cyclic layout (C2)</text>
      <text x="390" y="246" text-anchor="middle">speedup over the baseline version (higher is better)</text>
    </g>
    <g class="sc-bars">
      <path class="sc-s1" d="M200 14 h207.1 a4 4 0 0 1 4 4 v10 a4 4 0 0 1 -4 4 h-207.1 z"><title>Delta A100, 1024³ on 2 nodes: 2,455.5 ms per step, 1.00× vs. baseline</title></path>
      <path class="sc-s2" d="M200 34 h207.1 a4 4 0 0 1 4 4 v10 a4 4 0 0 1 -4 4 h-207.1 z"><title>DeltaAI GH200, 2048³ on 2 nodes: 3,508.6 ms per step, 1.00× vs. baseline</title></path>
      <path class="sc-s1" d="M200 64 h276.6 a4 4 0 0 1 4 4 v10 a4 4 0 0 1 -4 4 h-276.6 z"><title>Delta A100, 1024³ on 2 nodes: 1,847.6 ms per step, 1.33× vs. baseline</title></path>
      <path class="sc-s2" d="M200 84 h213.7 a4 4 0 0 1 4 4 v10 a4 4 0 0 1 -4 4 h-213.7 z"><title>DeltaAI GH200, 2048³ on 2 nodes: 3,402.4 ms per step, 1.03× vs. baseline</title></path>
      <path class="sc-s1" d="M200 114 h322.5 a4 4 0 0 1 4 4 v10 a4 4 0 0 1 -4 4 h-322.5 z"><title>Delta A100, 1024³ on 2 nodes: 1,587.7 ms per step, 1.55× vs. baseline</title></path>
      <path class="sc-s2" d="M200 134 h238.5 a4 4 0 0 1 4 4 v10 a4 4 0 0 1 -4 4 h-238.5 z"><title>DeltaAI GH200, 2048³ on 2 nodes: 3,054.8 ms per step, 1.15× vs. baseline</title></path>
      <path class="sc-s1" d="M200 164 h326.9 a4 4 0 0 1 4 4 v10 a4 4 0 0 1 -4 4 h-326.9 z"><title>Delta A100, 1024³ on 2 nodes: 1,566.4 ms per step, 1.57× vs. baseline</title></path>
      <path class="sc-s2" d="M200 184 h299.5 a4 4 0 0 1 4 4 v10 a4 4 0 0 1 -4 4 h-299.5 z"><title>DeltaAI GH200, 2048³ on 2 nodes: 2,440.7 ms per step, 1.44× vs. baseline</title></path>
    </g>
    <g class="sc-values">
      <text x="417.1" y="27">1.00×</text>
      <text x="417.1" y="47">1.00×</text>
      <text x="486.6" y="77">1.33×</text>
      <text x="423.7" y="97">1.03×</text>
      <text x="532.5" y="127">1.55×</text>
      <text x="448.5" y="147">1.15×</text>
      <text x="536.9" y="177">1.57×</text>
      <text x="509.5" y="197">1.44×</text>
    </g>
  </svg>
  <figcaption>Speedup of each code version over the baseline, with the optimizations added in turn (NCCL backend, results identical). The same changes pay off differently on the two machines. On Delta, one network card per node is the bottleneck, so sending less data (C1) helps most. On DeltaAI each GPU has its own network card, so the busiest GPU sets the pace and balancing the load (C2) matters most. Each machine's values come from three jobs; repeats of the same version on other nodes differ by up to 4%.</figcaption>
</figure>
</div>

The code itself also moves between machines unchanged. On DeltaAI's GH200 nodes it runs
2.0× faster on one node and 5.5× faster on two than on Delta's A100 nodes, mostly because
each GH200 has its own network card:

<div class="sc-page" markdown="0">
<figure class="sc-chart">
  <div class="sc-legend">
    <span><i class="sc-swatch sc-s1"></i>NVIDIA A100 40 GB (NCSA Delta)</span>
    <span><i class="sc-swatch sc-s2"></i>NVIDIA GH200 (NCSA DeltaAI)</span>
  </div>
  <svg viewBox="0 0 640 184" role="img" aria-labelledby="c2-hw-title c2-hw-desc">
    <title id="c2-hw-title">The same code on A100 and GH200 nodes, 1024 cubed</title>
    <desc id="c2-hw-desc">One node: 418 milliseconds per step on A100 and 211 on GH200, 2.0 times faster. Two nodes: 2.46 seconds on A100 and 0.45 seconds on GH200, 5.5 times faster.</desc>
    <g class="sc-grid">
      <line x1="160.0" y1="8" x2="160.0" y2="146"/>
      <line x1="302.9" y1="8" x2="302.9" y2="146"/>
      <line x1="445.7" y1="8" x2="445.7" y2="146"/>
    </g>
    <g class="sc-axis">
      <text x="160.0" y="164" text-anchor="middle">0 s</text>
      <text x="302.9" y="164" text-anchor="middle">1 s</text>
      <text x="445.7" y="164" text-anchor="middle">2 s</text>
      <text x="148" y="43" text-anchor="end" class="sc-group">1 node (4 GPUs)</text>
      <text x="148" y="107" text-anchor="end" class="sc-group">2 nodes (8 GPUs)</text>
      <text x="360" y="180" text-anchor="middle">time per step (lower is better)</text>
    </g>
    <g class="sc-bars">
      <path class="sc-s1" d="M160 16 h55.7 a4 4 0 0 1 4 4 v10 a4 4 0 0 1 -4 4 h-55.7 z"><title>1024³, 1 node (4 GPUs), A100 (Delta): 418.2 ms per step</title></path>
      <path class="sc-s2" d="M160 38 h26.1 a4 4 0 0 1 4 4 v10 a4 4 0 0 1 -4 4 h-26.1 z"><title>1024³, 1 node (4 GPUs), GH200 (DeltaAI): 210.8 ms per step</title></path>
      <path class="sc-s1" d="M160 80 h347.6 a4 4 0 0 1 4 4 v10 a4 4 0 0 1 -4 4 h-347.6 z"><title>1024³, 2 nodes (8 GPUs), A100 (Delta): 2,461.5 ms per step</title></path>
      <path class="sc-s2" d="M160 102 h60.1 a4 4 0 0 1 4 4 v10 a4 4 0 0 1 -4 4 h-60.1 z"><title>1024³, 2 nodes (8 GPUs), GH200 (DeltaAI): 448.5 ms per step</title></path>
    </g>
    <g class="sc-values">
      <text x="225.7" y="29">418 ms</text>
      <text x="196.1" y="51">211 ms  (2.0× faster)</text>
      <text x="517.6" y="93">2.46 s</text>
      <text x="230.1" y="115">448 ms  (5.5× faster)</text>
    </g>
  </svg>
  <figcaption>The same code and settings (1024³, NCCL, before the communication optimizations) on the two machines, with bitwise-identical results. On one node the GH200 is 2.0× faster. Across two nodes the gap grows to 5.5×: communication takes 2.32 s per step on Delta, with one network card per node, but 0.39 s on DeltaAI, with one per GPU (about 88 GB/s per node).</figcaption>
</figure>
</div>

## Scaling on NCSA Delta

Strong scaling on Delta's A100 nodes (4 GPUs and one Slingshot network card per node), before
the communication optimizations above. Each doubling of the node count keeps 91–96%
efficiency; full results and a log-log chart are on my
[SC'26 page]({{ '/conferences/sc26/' | relative_url }}#scaling-across-nodes).

<div class="table-responsive" markdown="1">

| Grid | 8 nodes (32 GPUs) | 16 nodes (64) | 32 nodes (128) | 64 nodes (256) | Efficiency, 8 → 64 nodes |
|---|---|---|---|---|---|
| 2048³ | 9.90 s | 5.36 s | 2.83 s | 1.49 s | 83% |
| 1024³ | 1.28 s | 0.70 s | 0.37 s | 0.19 s | 84% |
{: .table .table-sm .scaling-table}

</div>

**Weak scaling** (same grid points per GPU) on Delta stays at **86%** from 8 to 64 nodes:
1024³ → 2048³ and 2048³ → 4096³ (11.50 s per step on 256 A100s).

On DeltaAI the comparable figure is lower, about 41–43% from 2 to 16 nodes, but 2 nodes isn't
a fair baseline there. With 8 GPUs, half of each GPU's data stays on the node; with 64 GPUs,
94% has to leave it.

## Validation

<div class="table-responsive" markdown="1">

| Check | Result | Coverage |
|---|---|---|
| 3-D FFT vs. analytic Fourier modes | error ≤ 4.4 × 10⁻¹⁵ | 32³–1024³, 1–32 GPUs |
| Statistics vs. the CPU Fortran code | all 715 printed values identical, steps 0–10 | 32³ on 1, 2 and 4 GPUs |
| Fields vs. the earlier cuFFTMp version | bitwise identical | 256³–1024³, 4–8 GPUs |
| Same answer on any GPU count | fields bitwise identical | 1024³ on 4–256 GPUs |
| Same answer across machines (A100 vs. GH200) | 1024³ fields bitwise identical; 2048³ and 4096³ statistics identical | 4–256 GPUs |
| Each optimization changes nothing | bitwise identical (N1 within 5 × 10⁻¹⁶ and bitwise across GPU counts) | 128³–1024³ |
{: .table .table-sm .scaling-table}

</div>

## Lessons along the way

- **Keep the communication layer replaceable.** An earlier version used NVIDIA's cuFFTMp with
  NVSHMEM. Across nodes on Delta's network it hung unless a libfabric memory-registration cache
  was turned off, which made steps about 16× slower at 256³. I rebuilt the transposes on
  NCCL and MPI, after first checking the network with OSU all-to-all benchmarks at the real
  message sizes. At 512³ on 2 nodes the new path is 6.7× faster than that workaround.
- **Measure, don't assume.** `MPI_Alltoallw` with subarray datatypes avoids packing entirely
  but was 5.6× to 89× slower on GPU memory, while the packing it removes costs under 1% of a
  step. Forcing GPUDirect RDMA in NCCL made steps 27–28% slower. Of seven NCCL/libfabric
  settings, one helped.
- **Bitwise checks catch what tolerances miss.** The first version of the memory refactor
  differed by 3 × 10⁻¹⁶. Bisection traced it to a reordered kernel, and restoring the original
  order made it bitwise identical.
- **Check the launch, not just the answer.** Started the wrong way, a job can run N
  independent single-GPU copies that all "agree". Every run now verifies its rank count.

## Status and next steps

The code has so far run short benchmarks (15 steps) at full size; long production runs come
next. In progress:

- **8192³ on 128 DeltaAI nodes (512 GH200 GPUs):** a reservation has been requested. Based on
  the 4096³ run, I expect about 5.7 s per step, but this is an estimate, not a measurement yet.
- **Parallel checkpoint/restart** with MPI-IO, needed for long runs at 4096³ and above.
- **Forcing** for statistically stationary turbulence, and overlapping all-to-alls with FFTs.

<p class="text-muted small">All timings are GPU-timeline times on rank 0, from Nsight Systems; most are single runs, and repeats differ by 0.2–2%. Delta and DeltaAI results are not directly comparable (A100 40 GB with one network card per node vs. GH200 with four).</p>

## Acknowledgments

The first version of this code was developed on NYU's Greene and Torch clusters; thanks to NYU IT
High Performance Computing for its resources, services and staff expertise. The multi-node work
used Delta and DeltaAI at the National Center for Supercomputing Applications (NCSA) through an
allocation from the Advanced Cyberinfrastructure Coordination Ecosystem: Services & Support
(ACCESS) program, which is supported by U.S. National Science Foundation grants #2138259,
#2138286, #2138307, #2137603 and #2138296. Delta is supported by NSF award OAC 2005572 and the
State of Illinois; DeltaAI by NSF award OAC 2320345 and the State of Illinois.
