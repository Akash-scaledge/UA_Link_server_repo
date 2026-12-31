###############################################################################
# UALINK UPLI VIP – Verification Makefile
###############################################################################

PROJECT_NAME := ualink_upli

###############################################################################
# Directory Structure
###############################################################################
ROOT_DIR      := ../../..
TEST_DIR      := ../../
TB_DIR        := $(TEST_DIR)/tb_ualink_upli_back_to_back_sys

INCLUDE_DIR   := $(ROOT_DIR)/ualink_include
SRC_DIR       := $(ROOT_DIR)/src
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
 +incdir+$(ROOT_DIR)/Transaction_Layer/ualink_tl_tx_flit_transactor \
 +incdir+$(ROOT_DIR)/Transaction_Layer/ualink_tl_env \
 +incdir+$(ROOT_DIR)/Transaction_Layer/ualink_tl_common \
 +incdir+$(ROOT_DIR)/Transaction_Layer/ualink_tl_rx_flit_transactor \
 +incdir+$(ROOT_DIR)/Transaction_Layer/ualink_tl_adapter \
 +incdir+$(DL_DIR)/package \
 +incdir+$(DL_DIR)/src \
 +incdir+$(DL_DIR)/ualink_dl_tx_agent \
 +incdir+$(DL_DIR)/ualink_dl_rx_agent \
 +incdir+$(DL_DIR)/ualink_dl_env \
 +incdir+$(DL_DIR)/tb/env \
 +incdir+$(SRC_DIR) \
 +incdir+$(TB_DIR)/env \
 +incdir+$(TB_DIR)/test \
 +incdir+$(TB_DIR)/hdl \
 +incdir+$(TB_DIR)/pkg \
 +incdir+$(TB_DIR)/top

###############################################################################
# Package & Source Ordering (CRITICAL)
###############################################################################
BASE_PKG := \
 $(INCLUDE_DIR)/package/ualink_upli_pkg.sv \
 $(SRC_DIR)/ualink_upli_transaction.svh \
 $(SRC_DIR)/ualink_upli_orignator_transaction.sv \
 $(SRC_DIR)/ualink_upli_completer_transaction.sv \
 $(SRC_DIR)/ualink_upli_config.sv \
 $(INCLUDE_DIR)/package/ualink_tl_pkg.sv \
 $(SRC_DIR)/ualink_tl_transaction.sv

TOP_SV := \
 $(TB_DIR)/top/ualink_upli_top.sv

###############################################################################
# Simulation Control
###############################################################################
UVM_TEST  ?= ualink_upli_base_test
TOP       := ualink_upli_top   # module name in top/ualink_upli_top.sv
VERBOSITY ?= UVM_LOW
TIMEOUT   ?= 1000000
ITERATIONS ?= 1
SEED      ?= 1

SEEDS := $(shell shuf -i 1-100000 -n $(ITERATIONS))

###############################################################################
# Defines
###############################################################################
# UALINK_DL_TL_HAS_MSG_IND: ualink_tl_transaction has the field msg_ind. Without it the DL
# sends TL messages (credit release complete, poison) as ordinary data.
DEFINES := \
 +define+UALINK_UPLI \
 +define+UALINK_DL_TL_HAS_MSG_IND \
 +define+UPLI_CLK_PERIOD_NS=10 \
 +define+UPLI_RESET_DEASSERT_NS=100 \
 +define+UVM_NO_DEPRECATED \
 +define+UVM_OBJECT_MUST_HAVE_CONSTRUCTOR \
 +error+20

###############################################################################
# Waveform Control
###############################################################################
# Must match the `ifdef names used in ualink_upli_top.sv
ifdef FSDB
  DEFINES += +define+DUMP_FSDB
endif

ifdef VCD
  DEFINES += +define+DUMP_VCD
endif
ifdef VPD
  DEFINES += +define+DUMP_VPD
endif

###############################################################################
# Tool Detection (VCS)
###############################################################################
ifdef VCS_HOME
  ifndef UVM_HOME
    UVM := -ntb_opts uvm
  else
    UVM := +incdir+$(UVM_HOME)/src \
           $(UVM_HOME)/src/uvm_pkg.sv \
           $(UVM_HOME)/src/dpi/uvm_dpi.cc -CFLAGS -DVCS
  endif
else
  ERR_STATUS := 1
endif

###############################################################################
# Compile / Run Options
###############################################################################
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
# $(BASE_PKG) \

RUN_OPTS := \
 +UVM_TESTNAME=$(UVM_TEST) \
 +UVM_VERBOSITY=$(VERBOSITY) \
 +UVM_TIMEOUT=$(TIMEOUT)

###############################################################################
# Targets
###############################################################################
# [upli-trace] SIM_ARGS="..." passes extra plusargs to simv
#              (the transaction logs acc<ID>_s<station>_orig*.log are always written)
RUN_OPTS += $(SIM_ARGS)

all: check clean comp run

check:
ifdef ERR_STATUS
	@echo "ERROR: VCS_HOME is not set"
	@exit 1
endif

###############################################################################
# Compile
###############################################################################
comp:
	vcs $(COMP_OPTS) $(TOP_SV)

###############################################################################
# Run
###############################################################################
run:
	@for seed in $(SEEDS); do \
		echo "Running $(UVM_TEST) with SEED=$$seed"; \
		./simv -l $(UVM_TEST)_$$seed.log -cm_name $(UVM_TEST)_$$seed \
		 +ntb_random_seed=$$seed \
		 $(RUN_OPTS); \
	done

###############################################################################
# Wave Targets
###############################################################################
# Dump defines are compile-time, so recompile before running
fsdb:
	$(MAKE) clean comp run FSDB=1

vcd:
	$(MAKE) clean comp run VCD=1

vpd:
	$(MAKE) clean comp run VPD=1

###############################################################################
# Regression
###############################################################################
# Tests that send traffic between A and B. All of them go through the DL.
DL_TESTS := \
 upli_credit_stall_test \
 upli_hndshk_test \
 upli_wr_test \
 upli_rd_wr_test \
 upli_p2p_test \
 upli_credit_return_test \
 upli_mem_wr_rd_test \
 upli_sb_rand_test \
 upli_credit_init_test \
 upli_parity_test \
 upli_parity_drop_test \
 upli_spec_rules_test \
 upli_vc_credit_test \
 upli_b2a_test \
 upli_bidir_test \
 ualink_tl_flit_test \
 ualink_tl_bidir_rand_test \
 ualink_sys_config_test \
 ualink_multi_port_test

# No traffic from A to B: the base test and the tests of single TL blocks
OTHER_TESTS := \
 ualink_upli_base_test \
 ualink_tl_control_codec_test \
 ualink_tl_data_codec_test \
 ualink_tl_rx_unpack_test \
 ualink_tl_adapter_test \
 ualink_tl_flow_control_test \
 ualink_tl_tx_pack_test

# The parity tests allow only a fixed time for each check and a replay can take longer, so
# they get no random CRC errors. upli_parity_test runs with one corrupted DL Flit.
DL_ERROR_TESTS := $(filter-out upli_credit_stall_test upli_parity_test upli_parity_drop_test ualink_sys_config_test,$(DL_TESTS))

# Error injection, one error per run, chosen by +INJ=<name>. See test/ualink_err_inj_tests.sv.
UPLI_INJ := PARITY POISON RD_POISON DATA_BIT RD_DATA_BIT BAD_OFFSET NO_LAST BAD_STATUS BAD_TAG \
            DROP LOSE_CREDIT EXTRA_CREDIT
DL_INJ   := CRC DROP BAD_SEQ BAD_OP TL_FLIT_BIT

# try <name> <test> <text the log must have> <plusargs>
define TRY
	failed=0; runs=0; \
	try() { \
		log=$$1_$$2_$(SEED).log; runs=$$((runs + 1)); \
		./simv -l $$log -cm_name $$1_$$2_$(SEED) +ntb_random_seed=$(SEED) +UVM_TESTNAME=$$2 +UVM_VERBOSITY=$(VERBOSITY) \
		 +UVM_TIMEOUT=$(TIMEOUT) $(SIM_ARGS) $$4 > /dev/null 2>&1; \
		if grep -Eq "^UVM_ERROR : +0 *$$" $$log && grep -Eq "^UVM_FATAL : +0 *$$" $$log \
		   && grep -Eq "$$3" $$log; then echo "PASSED  $$2 ($$1)"; \
		else echo "FAILED  $$2 ($$1)  (see $$log)"; failed=$$((failed + 1)); fi; \
	}
endef

RESULT = echo "$@, seed $(SEED): $$failed of $$runs runs failed"; [ $$failed -eq 0 ]

# Every test, as "make run" runs it: no errors on the link. Then the test of all ports with
# other numbers of stations and ports.
regress: comp
	@$(TRY); \
	for test in $(DL_TESTS);    do try clean $$test "FLITs through the DL: [1-9]"; done; \
	for test in $(OTHER_TESTS); do try clean $$test "UVM Report"; done; \
	try ports_1x1 ualink_multi_port_test "all 64 Requests were answered"  "+NUM_STATIONS=1 +NUM_PORTS=1"; \
	try ports_1x4 ualink_multi_port_test "all 256 Requests were answered" "+NUM_STATIONS=1 +NUM_PORTS=4"; \
	try ports_2x1 ualink_multi_port_test "all 128 Requests were answered" "+NUM_STATIONS=2 +NUM_PORTS=1"; \
	try ports_2x2 ualink_multi_port_test "all 256 Requests were answered" "+NUM_STATIONS=2 +NUM_PORTS=2"; \
	$(RESULT)

# CRC errors on the link: 5% of all DL Flits, then one DL Flit. The replay repairs them.
regress_dl_err: comp
	@$(TRY); \
	for test in $(DL_ERROR_TESTS); do try errors $$test "DL replay: [1-9][0-9]* DL Flits corrupted" +DL_CORRUPT_RATE=50; done; \
	for test in upli_parity_test ualink_tl_flit_test; do \
		try one $$test "DL replay: 1 DL Flits corrupted, 1 replays" +DL_CORRUPT_FLIT=5; done; \
	$(RESULT)

# One error from the injector of UPLI or DL: detected, or repaired by the DL
regress_inj: comp
	@$(TRY); \
	for e in $(UPLI_INJ); do try $$e upli_err_inj_test      "INJ=$$e: injected once" +INJ=$$e; done; \
	for e in $(DL_INJ);   do try $$e ualink_dl_err_inj_test "INJ=$$e: injected once" +INJ=$$e; done; \
	$(RESULT)

###############################################################################
# Functional coverage
###############################################################################
# Every run adds its bins to simv.vdb. Give all targets in one command, a new compile can
# start simv.vdb again:
#   make -k clean regress regress_dl_err regress_inj cov
cov:
	urg -dir simv.vdb -metric group -format both -report cov_report
	@echo "Report: cov_report/dashboard.html, as text: cov_report/groups.txt and grpinfo.txt"

###############################################################################
# Clean
###############################################################################
clean:
	rm -rf simv* csrc *.log *.key *.fsdb *.vcd
	rm -rf work vcs_compile.log cov_report

###############################################################################
# Help
###############################################################################
help:
	@echo "UALINK UPLI VIP Makefile"
	@echo ""
	@echo "Targets:"
	@echo "  make comp          Compile only"
	@echo "  make run           Run single test"
	@echo "  make fsdb          Run with FSDB"
	@echo "  make vcd           Run with VCD"
	@echo "  make regress         Run all tests, through the DL"
	@echo "  make regress_dl_err  Run with CRC errors on the link (DL replay)"
	@echo "  make regress_inj     Inject every kind of UPLI and DL error, one per run"
	@echo "  make cov             Functional coverage report, see README section 4"
	@echo "  make clean         Cleanup"
	@echo ""
	@echo "Variables:"
	@echo "  UVM_TEST=<test>"
	@echo "  VERBOSITY=UVM_LOW|UVM_MEDIUM|UVM_HIGH"
	@echo "  TIMEOUT=<cycles>"
	@echo "  ITERATIONS=<N>     runs of make run, random seeds"
	@echo "  SEED=<N>           seed of the regress targets"
	@echo "  SIM_ARGS=<plusargs>, for example:"
	@echo "    +DL_CORRUPT_RATE=<n of 1000>"
	@echo "    +DL_CORRUPT_FLIT=<n>  +DL_DELAY=<flit times>"
	@echo "    +NUM_STATIONS=<n>  +NUM_PORTS=<1|2|4 per station>   (default 2 and 4)"
