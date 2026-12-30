PYTHON ?= python3
TARGETS := baseline cg icg oi oi_v power
.PHONY: formal all lint vectors models rtl synth gates extra intent summary
all: summary

lint:
	$(PYTHON) scripts/lint.py

vectors:
	$(PYTHON) verification/vectors.py

models:
	sh scripts/models.sh

rtl: $(addprefix rtl-,$(TARGETS))
synth: $(addprefix map-,$(TARGETS))
gates: $(addprefix gate-,$(TARGETS))

rtl-%: vectors
	$(PYTHON) scripts/sim.py $* rtl

map-%:
	$(PYTHON) scripts/map.py $*

gate-%: map-% vectors models
	$(PYTHON) scripts/sim.py $* gate

extra: map-power models
	sh verification/extra.sh

intent:
	$(PYTHON) scripts/check_intent.py
	tclsh verification/check_genus.tcl

summary: rtl gates extra lint intent formal
	$(PYTHON) scripts/summary.py

formal: prove-cmp prove-oi_proof prove-equivalence

prove-%:
	mkdir -p build
	yosys -s scripts/$*.ys > build/$*.log 2>&1
	grep 'Equivalence successfully proven' build/$*.log
