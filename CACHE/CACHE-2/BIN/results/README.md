# Evidence from the clean run

The logs come from the open-source flow. Build paths in the logs refer to the regenerated build directory. The working directory and tool prefix are abbreviated. The original probe uses the uploaded RTL and is saved as text to keep it out of RTL file lists.

Each target folder contains the synthesis script and log, the mapped Verilog, the RTL and gate test logs, and three timing reports. The reports give the worst path for each timing group. SAT messages about unproven points in the first pass are followed by induction and the final equivalence status. See the last EQUIV_STATUS section.

Use the top-level Makefile to regenerate the trace, Liberty simulation models, and reports. The Genus Tcl and UPF checks are structural checks. No Cadence-generated artifacts are included.
