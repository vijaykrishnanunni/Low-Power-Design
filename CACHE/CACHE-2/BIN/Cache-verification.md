# Cache corrections and verification

**All five cache implementations and the power wrapper passed RTL and mapped simulation.** The six SKY130 netlists met the selected 10 ns period across TT, SS and FF in pre-layout timing analysis. The smallest setup slack was **+0.1449 ns** at SS. The smallest hold slack was **+0.1364 ns** at FF.

**Power sign-off remains open.** The UPF files passed project-specific static checks. Cadence Genus and Xcelium were unavailable. The supplied libraries contain an integrated clock gate and a zero-clamp isolation cell. No characterized power switch or retention flip-flop was identified. The power-wrapper netlist includes 68 explicit isolation cells. It has no implemented retention cells or power switch.

## What failed and what changed

| Where | Finding | Correction |
| --- | --- | --- |
| All five RTL files | During reset the CPU saw ready even though a request would be discarded. | Suppress acceptance and response generation during reset. |
| All five RTL files | A response coincident with memory request acceptance was lost. The controller stayed in MISS_WAIT. | Capture on that handshake and enter FILL directly. A later return still uses MISS_WAIT. Ignore early pulses during stalls. |
| Cache storage | Reset and non-reset storage shared an event block. Separate clocked processes also shared a reset loop index in the low-power variants. | Separate the tag/data flops from resettable validity bits. Give the LRU reset process its own counter. |
| Hit path | Selecting the entire line after tag comparison left too little time for the word and byte muxes at SS. | Compute both 32-bit results in parallel with tag lookup and select using the two valid hit flags. |
| Clock-gated variants | The FSM clock could run during stalls and hits. Reset could cut short a high gated-clock pulse in the explicit gate. | Update the state flops only on transitions. Sample enable and reset during the low clock phase. Use the library gate for mapping. |
| Module names | Both clock-gated versions shared a top. Both isolated versions shared another. | Use `cache_2way_clock_gated_icg` and `cache_2way_clock_gated_oi_v` for the two alternatives. |
| UPF and wrapper | The main file gave the root cache parent isolation without an always-on parent. Sleep had no switch. A separate example also drove the switched rail externally. | Place `u_cache` inside `cache_power_top`, use real PMU inputs, assign one driver per rail, and define legal normal and sleep rows. |
| Voltage | The archive illustrated a 1.8 V feed producing 1.2 V through a switch. The supplied views have no 1.2 V characterization. | Use 1.8 V on the live TT rails. A 1.2 V design would need a suitable source, libraries and crossing strategy. |
| Genus and SDC | The logs show duplicate corner cells, missing INVX1, late clock-gating setup and unusable basic gates. Two SDC files disagreed on the period. | Load one corner per run, enable clock gating before elaboration and use the SKY130 buf_2 X pin. Both base SDC copies now use 10 ns. The exact Genus basic-gate failure needs a lab rerun. |
| Liberty files | TT had a second default referring to undefined OC. The default preceded the operating-condition declaration in all three views. | Correct the header order and remove the duplicate TT default. Cell data and timing tables remain unchanged. |

Search for `EDIT:` in the corrected sources. The CPU interface, 256-byte capacity, two ways, four sets, byte lane order and single outstanding miss are preserved.

## Reproduced failure

The original five implementations were tested with a word request at `0x184`. The memory accepted the request for line `0x180` and returned a line containing `0x12345678` in each word on the same edge.

| Observation | Original versions | Corrected versions |
| --- | --- | --- |
| Ready during reset | 1 | 0 |
| Response in FILL immediately after acceptance | Missing | Valid, data 0x12345678 |
| Four clocks later without another response | MISS_WAIT, ready 0 | IDLE, ready 1 |

## Test coverage

- Verilator 5.032 lint passed with only the file-name matching rule disabled. Icarus 12.0 compiled all tops together and separately checked the Verilog-2005 source.
- A Python reference model keeps recently used line addresses in order independently of the RTL way indices. Seed 413 generated 3,740 cycles per run. Each cycle checked all 68 output bits with four-state comparisons.
- Each of the 12 functional replays completed 834 reads, including 390 words and 444 bytes, 353 hits and 481 misses. The trace exercised 473 evictions, 74 same-cycle fills, 689 stalled request cycles, all sets and byte offsets, a held CPU request, the highest addresses and reset during each miss phase.
- Separate tests checked the low-phase clock latch, a reset during the high pulse, masked lookup operands, PMU request blocking and reset-on-wake. Forcing all 68 child outputs to X and then 1 produced all zeros under isolation in the behavioral and explicit-cell wrapper tests.
- The retained-state sequence kept power present. It checked protocol and data continuity only. Save, electrical power loss, corruption and restore still need a power-aware simulator with retention models.
- Yosys proved 3,419 comparison points for baseline versus inferred clock gating, 2,695 for baseline versus isolated SV, and 3,460 for isolated SV versus Verilog. The induction checks assume aligned state and use async2sync. Inactive lookup operands are intentionally excluded from internal matching in the isolated comparison. They are checked in simulation. The explicit gated-clock design and wrapper were verified through simulation.
- Both UPF alternatives passed Tcl parsing and project checks of the elaborated hierarchy, controls, supply connections, switch definition where applicable, isolation cell polarity and power-state table. OpenLEC 0.2.2 parsed a subset. Its unsupported commands are listed in `results/intent.log`. The Genus script passed 27 Tcl path and flow checks with stand-in commands.

## Mapping and timing

Yosys 0.52 and ABC mapped the designs using the supplied slow-corner HD library. OpenSTA 2.0.17 analyzed each unchanged netlist separately at TT (1.80 V, 25 °C), SS (1.60 V, 100 °C) and FF (1.65 V, 100 °C). Each build has 2,552 flip-flops. The values below are in nanoseconds except for cell counts and summed Liberty area.

| Build | ICGs | Clamps | Cell area | TT setup | SS setup | FF setup | Worst hold |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Baseline | 0 | 0 | 116,953.42 | 2.8762 | 0.1476 | 3.5566 | 0.2686 |
| Inferred clock gating | 11 | 0 | 77,065.16 | 2.8490 | 0.1892 | 3.5823 | 0.1364 |
| Explicit clock gating | 5 | 0 | 113,453.81 | 2.9510 | 0.2798 | 3.5910 | 0.1364 |
| Isolated SV | 11 | 0 | 76,407.03 | 2.8886 | 0.1449 | 3.4515 | 0.1364 |
| Isolated Verilog | 11 | 0 | 76,407.03 | 2.8886 | 0.1449 | 3.4515 | 0.1364 |
| Power wrapper | 11 | 68 | 83,571.40 | 2.8870 | 0.2772 | 3.4082 | 0.1364 |

The inferred flow groups flops by common enable, including individual line banks. The explicit version has five RTL groups. The scripts exclude integrated-enable flops to let ABC buffer the high-fanout write-enable logic. The wrapper also uses a different mapping recipe and output buffers. Areas depend on these choices. No power savings were measured.

## Assumptions and remaining checks

- The 10 ns period follows the uploaded Genus constraints. The other file's 1 ns target was not verified. Input delays are 0.20 to 2.00 ns, output delays are −0.10 to 2.00 ns and the output load is 50 fF. Setup and hold uncertainties are 0.20 and 0.10 ns.
- Reset assertion is asynchronous. The timing model assumes the upstream circuit releases reset 1 to 2 ns after a rising edge. Confirm this at integration. An early 0.20 ns release produced a removal violation. Recovery, removal and clock-gating checks remain enabled.
- OpenSTA listed five unconstrained endpoints in each run. All are the tied-low `mem_req_addr[4:0]` alignment bits. All 292 data input bits and 68 output bits were selected by the SDC. The wrapper has four additional PMU inputs.
- Results use ideal clocks and pre-layout loads. Check clock-tree buffering, transition, fanout, capacitance, routed parasitics and post-route timing in implementation. The supplied non-monotonic wire-load entries were left intact. The separate original 0.20 ns transition and 20-fanout targets were not certified.
- For an externally switched rail and reset on wake, use `cache_external.upf`. For the retained-cache architecture, use `cache_power.upf` with suitable low-power cells. Choose one file. The open-source flow instantiates the isolation cells explicitly and does not synthesize UPF.

The archive includes the build commands in `README.md`, full timing paths and mapped netlists under `results/<build>/`, and all 18 timing results in `results/summary.csv`.
