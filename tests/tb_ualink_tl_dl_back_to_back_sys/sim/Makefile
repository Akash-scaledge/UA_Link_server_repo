###############################################################################
# UALINK TL + DL integration test bench - Makefile (Synopsys VCS)
#
#   make comp                                  compile only
#   make run UVM_TEST=ualink_tl_flit_test      run one test
#   make regress                               compile, run all tests, summary
#   make regress_r2                            the same with DL Release 2 (replay)
#   make help                                  all options
###############################################################################

###############################################################################
# Directory Structure
###############################################################################
ROOT_DIR      := ../../..
TB_DIR        := ..
UPLI_TB_DIR   := ../../tb_ualink_upli_back_to_back_sys
DL_TB_DIR     := ../../tb_ualink_dl_back_to_back_sys
INCLUDE_DIR   := $(ROOT_DIR)/ualink_include
TL_DIR        := $(ROOT_DIR)/Transaction_Layer
DL_DIR        := $(ROOT_DIR)/Data_Link_Layer

###############################################################################
# Include Paths
###############################################################################
INCL := \
 +incdir+$(INCLUDE_DIR)/define \
 +incdir+$(INCLUDE_DIR)/includes \
 +incdir+$(INCLUDE_DIR)/interface \
 +incdir+$(INCLUDE_DIR)/package \
 +incdir+$(ROOT_DIR)/ualink_upli_orignator_agent \
 +incdir+$(ROOT_DIR)/ualink_upli_completer_agent \
 +incdir+$(ROOT_DIR)/ualink_upli_env \
 $(addprefix +incdir+,$(wildcard $(TL_DIR)/*)) \
 +incdir+$(ROOT_DIR)/src \
 +incdir+$(UPLI_TB_DIR)/env \
 +incdir+$(UPLI_TB_DIR)/test \
 +incdir+$(UPLI_TB_DIR)/hdl \
 +incdir+$(UPLI_TB_DIR)/pkg \
 +incdir+$(UPLI_TB_DIR)/top \
 +incdir+$(DL_DIR)/package \
 +incdir+$(DL_DIR)/src \
 +incdir+$(DL_DIR)/ualink_dl_tx_agent \
 +incdir+$(DL_DIR)/ualink_dl_rx_agent \
 +incdir+$(DL_DIR)/ualink_dl_env \
 +incdir+$(DL_TB_DIR)/env \
 +incdir+$(TB_DIR)/env \
 +incdir+$(TB_DIR)/pkg \
 +incdir+$(TB_DIR)/top

###############################################################################
# Package & Source Ordering (CRITICAL)
###############################################################################
# ualink_upli_top.sv includes the UPLI and TL packages and their test bench.
SOURCES := \
 $(UPLI_TB_DIR)/top/ualink_upli_top.sv \
 $(DL_DIR)/package/ualink_dl_pkg.sv \
 $(TB_DIR)/pkg/ualink_tl_dl_tb_pkg.sv \
 $(TB_DIR)/top/ualink_tl_dl_top.sv

###############################################################################
# Simulation Control
###############################################################################
UVM_TEST  ?= ualink_tl_flit_test
VERBOSITY ?= UVM_LOW
TIMEOUT   ?= 1000000
SEED      ?= 1
SIM_ARGS  ?=

# Tests of the UPLI/TL test bench that send FLITs between the two TLs
REGRESS_TESTS := \
 upli_p2p_test \
 upli_credit_return_test \
 upli_mem_wr_rd_test \
 upli_sb_rand_test \
 upli_credit_init_test \
 upli_parity_test \
 upli_spec_rules_test \
 upli_vc_credit_test \
 upli_b2a_test \
 upli_bidir_test \
 ualink_tl_flit_test \
 ualink_tl_bidir_rand_test

# Release 2 with random CRC errors. upli_parity_test allows only 600 ns for each check and
# a recovery can take longer, so it gets one corrupted DL Flit instead.
R2_ERROR_TESTS := $(filter-out upli_parity_test,$(REGRESS_TESTS))

###############################################################################
# Defines
###############################################################################
# UALINK_DL_TL_HAS_MSG_IND: ualink_tl_transaction has the field msg_ind. Without it
# the DL sends TL messages (credit release complete, poison) as ordinary data.
DEFINES := \
 +define+UALINK_UPLI \
 +define+UALINK_DL_TL_HAS_MSG_IND \
 +define+UPLI_CLK_PERIOD_NS=10 \
 +define+UPLI_RESET_DEASSERT_NS=100 \
 +define+UVM_NO_DEPRECATED \
 +define+UVM_OBJECT_MUST_HAVE_CONSTRUCTOR \
 +error+20

# Waveforms, same name as in ualink_upli_top.sv
ifdef FSDB
  DEFINES += +define+DUMP_FSDB
endif

###############################################################################
# Tool Detection (VCS)
###############################################################################
ifndef UVM_HOME
  UVM := -ntb_opts uvm
else
  UVM := +incdir+$(UVM_HOME)/src \
         $(UVM_HOME)/src/uvm_pkg.sv \
         $(UVM_HOME)/src/dpi/uvm_dpi.cc -CFLAGS -DVCS
endif

COMP_OPTS := \
 -sverilog \
 -full64 \
 -timescale=1ns/1ps \
 -debug_access+all \
 -kdb \
 -l vcs_compile.log \
 $(UVM) \
 $(INCL) \
 $(DEFINES)

RUN_OPTS := \
 +UVM_VERBOSITY=$(VERBOSITY) \
 +UVM_TIMEOUT=$(TIMEOUT) \
 $(SIM_ARGS)

###############################################################################
# Targets
###############################################################################
.PHONY: all check comp run regress regress_r2 clean help

all: comp run

check:
	@if [ -z "$(VCS_HOME)" ]; then echo "ERROR: VCS_HOME is not set"; exit 1; fi

comp: check
	vcs $(COMP_OPTS) $(SOURCES)

run:
	./simv -l $(UVM_TEST)_$(SEED).log +ntb_random_seed=$(SEED) +UVM_TESTNAME=$(UVM_TEST) $(RUN_OPTS)

# A test passes when it ends without errors AND its FLITs went through the DL.
# The last run corrupts a DL Flit and must report a CRC error.
regress: comp
	@failed=0; \
	for test in $(REGRESS_TESTS); do \
		log=$${test}_$(SEED).log; \
		./simv -l $$log +ntb_random_seed=$(SEED) +UVM_TESTNAME=$$test $(RUN_OPTS) > /dev/null 2>&1; \
		if grep -Eq "^UVM_ERROR : +0 *$$" $$log && grep -Eq "^UVM_FATAL : +0 *$$" $$log \
		   && grep -Eq "FLITs through the DL: [1-9]" $$log; then echo "PASSED  $$test"; \
		else echo "FAILED  $$test  (see $$log)"; failed=$$((failed + 1)); fi; \
	done; \
	log=dl_corrupt_flit_$(SEED).log; \
	./simv -l $$log +ntb_random_seed=$(SEED) +UVM_TESTNAME=ualink_tl_flit_test $(RUN_OPTS) +DL_CORRUPT_FLIT=5 > /dev/null 2>&1; \
	if grep -Eq "^UVM_ERROR .*DL_RX_CRC" $$log; then echo "PASSED  corrupted DL Flit is detected"; \
	else echo "FAILED  corrupted DL Flit is not detected  (see $$log)"; failed=$$((failed + 1)); fi; \
	echo "Seed $(SEED): $$failed of $$(($(words $(REGRESS_TESTS)) + 1)) runs failed"; \
	[ $$failed -eq 0 ]

# DL Release 2: no errors, CRC errors in 5% of the DL Flits in both directions, and one
# corrupted DL Flit. The TL must not notice any of it.
regress_r2: comp
	@failed=0; runs=0; \
	try() { \
		log=r2_$$1_$$2_$(SEED).log; runs=$$((runs + 1)); \
		./simv -l $$log +ntb_random_seed=$(SEED) +UVM_TESTNAME=$$2 $(RUN_OPTS) +DL_RELEASE2 $$4 > /dev/null 2>&1; \
		if grep -Eq "^UVM_ERROR : +0 *$$" $$log && grep -Eq "^UVM_FATAL : +0 *$$" $$log \
		   && grep -Eq "FLITs through the DL: [1-9]" $$log && grep -Eq "Release 2: $$3" $$log; then echo "PASSED  $$2 ($$1)"; \
		else echo "FAILED  $$2 ($$1)  (see $$log)"; failed=$$((failed + 1)); fi; \
	}; \
	for test in $(REGRESS_TESTS);  do try clean  $$test "0 DL Flits corrupted, 0 replays"; done; \
	for test in $(R2_ERROR_TESTS); do try errors $$test "[1-9][0-9]* DL Flits corrupted" +DL_CORRUPT_RATE=50; done; \
	for test in upli_parity_test ualink_tl_flit_test; do try one $$test "1 DL Flits corrupted, 1 replays" +DL_CORRUPT_FLIT=5; done; \
	echo "Release 2, seed $(SEED): $$failed of $$runs runs failed"; \
	[ $$failed -eq 0 ]

clean:
	rm -rf simv simv.* csrc vc_hdrs.h ucli.key verdi_config_file *.log *.fsdb

help:
	@echo "Targets:   comp  run  regress  regress_r2  clean"
	@echo "Variables: UVM_TEST=<test>  SEED=<n>  VERBOSITY=UVM_LOW|UVM_MEDIUM|UVM_HIGH"
	@echo "           SIM_ARGS=\"<more simv arguments>\"  TIMEOUT=<ns>"
	@echo "           FSDB=1  compile with waveforms"
	@echo "Tests:     $(REGRESS_TESTS)"
