# Low-power cache project

Start with `CACHE/cache_1/cache_cg_opiso/cache_2way_clock_gated_oi.sv` for the standalone low-power core. To use power intent, also compile `cache_power_top.sv` and select `cache_power_top`. Search the sources for `EDIT:` to find the changes. The verification report is in [Cache-verification.md](Cache-verification.md).

## Which implementation to use

| Build key | Top module | Source below CACHE |
| --- | --- | --- |
| baseline | `cache_2way_baseline` | `cache_0/cache0.sv` |
| cg | `cache_2way_clock_gated` | `cache_1/cache_cg/cache_1_genus_cg.sv` |
| icg | `cache_2way_clock_gated_icg` | `cache_1/cache_cg/cache_icg_rtl.sv` |
| oi | `cache_2way_clock_gated_oi` | `cache_1/cache_cg_opiso/cache_2way_clock_gated_oi.sv` |
| oi_v | `cache_2way_clock_gated_oi_v` | `cache_1/cache_cg_opiso/cache_lp.v` |
| power | `cache_power_top` | The oi source plus `cache_1/cache_cg_opiso/cache_power_top.sv` |

The explicit clock gate and Verilog versions have new top names because the originals collided with the cg and oi tops. The five core interfaces stay unchanged. The wrapper adds four active-high PMU inputs. Do not compile a mapped netlist together with its source RTL.

## Interface contract

The cache is read-only, 256 bytes total, with four sets, two ways and 32-byte lines. A request transfers at a rising edge with `req_valid && req_ready`. A hit returns combinationally in that same cycle. The consumer must always accept a valid response. A miss allows one outstanding line request and holds its aligned address until accepted. The memory can return the whole line on that edge or pulse `mem_resp_valid` later. The next cycle is FILL. Memory must cancel old responses on reset.

Use `req_size=1` for 4-byte-aligned words and `req_size=0` for zero-extended bytes. Byte zero occupies bits 7 through 0. Unaligned word reads are outside the interface contract.

## Reproduce the verified flow

Run commands at the extracted project root. The verification used Python 3.12 with tkinter, Tcl 8.6, GNU Make, Icarus Verilog 12.0, Verilator 5.032, Yosys 0.52 with ABC and OpenSTA 2.0.17 (`sta`). OpenLEC 0.2.2 is optional for an extra subset parse. Ensure the tools are on PATH.

```sh
make -j4 all
```

| Command | Work performed |
| --- | --- |
| `make rtl` | Generate the independent reference trace and check all six tops |
| `make lint` | Run Verilator and check combined elaboration and Verilog-2005 compatibility |
| `make -j4 synth` | Map each design to SS cells and check each netlist at TT, SS and FF |
| `make -j4 gates` | Rebuild and simulate the mapped netlists |
| `make extra` | Check clock pulse integrity and the power wrapper, including explicit isolation cells |
| `make intent` | Check project UPF expectations, hierarchy, library functions and Genus Tcl branches |
| `make -j3 formal` | Run three RTL equivalence comparisons |
| `make gate-oi` | Synthesize and replay the isolated core only |

New runs go to `build/`. The supplied logs and mapped netlists are in `results/`. The ABC recipes use different gate choices for the wrapper to account for the additional isolation delay. The gate simulations use library-derived zero-delay logic models plus the clock gate statetable model in `verification/dlclkp_model.v`.

## Cadence Genus

The Genus launcher is provided for the user's lab installation. Its Tcl branches and paths were checked using stand-in commands. Cadence execution remains unverified. Launch each design in a fresh session from the project root.

```sh
script=CACHE/cache_1/cache_cg_opiso/genus/run.tcl
CACHE_MODE=baseline CACHE_CORNER=tt genus -files "$script"
CACHE_MODE=oi CACHE_CORNER=tt genus -files "$script"
CACHE_MODE=external CACHE_CORNER=tt genus -files "$script"
CACHE_MODE=intent CACHE_CORNER=tt genus -files "$script"
```

Use `baseline`, `cg`, `icg`, `oi` or `oi_v` for standalone runs. Use `external` to apply the isolation and reset-on-wake UPF. Use `intent` to read and apply the switch and retention file without mapping. The optional `full` mode attempts implementation with the full intent. Supply a matching additional low-power Liberty file via `CACHE_LP_LIB` and verify its switch and retention mappings before using that mode. The bundled HD library lacks those cells.

The default is `oi` at TT. Each invocation selects one of `tt`, `ss` or `ff`. The nominal UPF targets TT. Confirm voltage bindings before using it with other operating conditions. The output folder is `CACHE/cache_1/cache_cg_opiso/genus/output/<mode>_<corner>/`. Power reporting is vectorless unless activity is supplied in the lab.

## Power controls

The external PMU must stop new requests and wait for `req_ready=1` with `req_valid=0` and no pending memory response. Do not isolate an active transfer. Keep the clock stopped during actual rail switching and follow the selected cells' timing requirements.

| Intent | Power-down and wake sequence |
| --- | --- |
| `cache_external.upf` | Keep save and restore low. Assert isolation, assert sleep, switch the external rail off. Assert reset, restore power and wait for a stable rail. Clear sleep, release reset safely under isolation, then remove isolation. The next read misses. |
| `cache_power.upf` | Assert isolation, pulse save while powered, then assert sleep. Clear sleep, wait for stable power, pulse restore, then release isolation. Keep reset inactive throughout a retained sleep. |

With `UPF_NATIVE`, the tool owns isolation insertion. With `SKY130_ISO`, the open-source wrapper directly instantiates the 68 clamps. With neither definition, the wrapper implements a functional clamp. The open-source simulation keeps the supply present and injects unknowns for isolation testing. A real retention test requires a power-aware simulator.
