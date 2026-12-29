###############################################################################
# UALINK DL VIP - Back-to-back test bench Makefile (Synopsys VCS)
#
#   make comp                                      compile only
#   make run UVM_TEST=ualink_dl_carry_test         run one test
#   make regress                                   compile, run all tests, summary
#   make regress_r2                                the same for the Release 2 tests
#   make regress COV=1                             the same with line coverage
#   make cov                                       coverage report, after a regress
#   make help                                      all options
###############################################################################

###############################################################################
# Directory Structure
###############################################################################
ROOT_DIR      := ../../..
TB_DIR        := ..
INCLUDE_DIR   := $(ROOT_DIR)/ualink_include
SRC_DIR       := $(ROOT_DIR)/src
TL_DIR        := $(ROOT_DIR)/Transaction_Layer
DL_DIR        := $(ROOT_DIR)/Data_Link_Layer

###############################################################################
# Include Paths
###############################################################################
# The DL package needs ualink_tl_transaction, and the TL package needs UPLI.
# Every folder of the TL is used, so newer TL deliveries are found as well.
INCL := \
 +incdir+$(INCLUDE_DIR)/define \
 +incdir+$(INCLUDE_DIR)/includes \
 +incdir+$(INCLUDE_DIR)/interface \
 +incdir+$(INCLUDE_DIR)/package \
 +incdir+$(ROOT_DIR)/ualink_upli_orignator_agent \
 +incdir+$(ROOT_DIR)/ualink_upli_completer_agent \
 +incdir+$(ROOT_DIR)/ualink_upli_env \
 $(addprefix +incdir+,$(wildcard $(TL_DIR)/*)) \
 +incdir+$(SRC_DIR) \
 +incdir+$(DL_DIR)/package \
 +incdir+$(DL_DIR)/src \
 +incdir+$(DL_DIR)/ualink_dl_tx_agent \
 +incdir+$(DL_DIR)/ualink_dl_rx_agent \
 +incdir+$(DL_DIR)/ualink_dl_env \
 +incdir+$(TB_DIR)/env \
 +incdir+$(TB_DIR)/test \
 +incdir+$(TB_DIR)/pkg \
 +incdir+$(TB_DIR)/top

###############################################################################
# Package & Source Ordering (CRITICAL)
###############################################################################
SOURCES := \
 $(INCLUDE_DIR)/package/ualink_upli_pkg.sv \
 $(INCLUDE_DIR)/package/ualink_tl_pkg.sv \
 $(DL_DIR)/package/ualink_dl_pkg.sv \
 $(TB_DIR)/pkg/ualink_dl_tb_pkg.sv \
 $(TB_DIR)/top/ualink_dl_top.sv

###############################################################################
# Simulation Control
###############################################################################
UVM_TEST  ?= ualink_dl_single_flit_test
VERBOSITY ?= UVM_LOW
TIMEOUT   ?= 100000000
SEED      ?= 1
SIM_ARGS  ?=

REGRESS_TESTS := \
 ualink_dl_single_flit_test \
 ualink_dl_two_flit_test \
 ualink_dl_carry_test \
 ualink_dl_full_rate_test \
 ualink_dl_msg_bits_test \
 ualink_dl_random_test \
 ualink_dl_crc_error_test \
 ualink_dl_adapter_error_test \
 ualink_dl_crc_random_test \
 ualink_dl_seq_error_test \
 ualink_dl_hdr_error_test \
 ualink_dl_nop_test

# Release 2 (cfg.llr_enable = 1), milestones M1 to M5
R2_TESTS := \
 ualink_dl_header_golden_test \
 ualink_dl_explicit_interval_test \
 ualink_dl_nop_idle_test \
 ualink_dl_nop_mix_test \
 ualink_dl_link_up_test \
 ualink_dl_link_down_test \
 ualink_dl_link_fault_test \
 ualink_dl_link_restart_test \
 ualink_dl_ack_basic_test \
 ualink_dl_ack_multiple_test \
 ualink_dl_ack_duplicate_test \
 ualink_dl_ack_invalid_test \
 ualink_dl_seq_wrap_test \
 ualink_dl_seq_calc_test \
 ualink_dl_seq_invalid_test \
 ualink_dl_reserve_commit_test \
 ualink_dl_buffer_full_test \
 ualink_dl_rx_buffer_test \
 ualink_dl_replay_golden_test \
 ualink_dl_replay_one_test \
 ualink_dl_replay_many_test \
 ualink_dl_replay_traffic_test \
 ualink_dl_request_groups_test \
 ualink_dl_request_lost_test \
 ualink_dl_request_invalid_test \
 ualink_dl_request_window_test \
 ualink_dl_ack_in_replay_test \
 ualink_dl_replay_first_lost_test \
 ualink_dl_crc_burst_test \
 ualink_dl_silent_loss_test \
 ualink_dl_ack_timeout_test \
 ualink_dl_ack_timeout_default_test \
 ualink_dl_reset_in_replay_test \
 ualink_dl_random_errors_test \
 ualink_dl_tl_refuse_test \
 ualink_dl_tl_refuse_traffic_test \
 ualink_dl_tl_queue_test

###############################################################################
# Defines
###############################################################################
DEFINES := \
 +define+UALINK_UPLI \
 +define+UPLI_CLK_PERIOD_NS=10 \
 +define+UPLI_RESET_DEASSERT_NS=100 \
 +define+UVM_NO_DEPRECATED \
 +define+UVM_OBJECT_MUST_HAVE_CONSTRUCTOR \
 +error+20

# Only for a TL whose ualink_tl_transaction has the field msg_ind
ifdef TL_MSG_IND
  DEFINES += +define+UALINK_DL_TL_HAS_MSG_IND
endif

###############################################################################
# Code Coverage (COV=1)
###############################################################################
# The DL is written in classes. VCS covers the lines of class code only with
# "-cm_line svtb"; condition and branch coverage are not used for that reason.
# Functional coverage is always collected.
ifdef COV
  COV_COMP := -cm line -cm_line svtb
  COV_RUN   = -cm line -cm_name $(1)_$(SEED)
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
 $(DEFINES) \
 $(COV_COMP)

RUN_OPTS := \
 +UVM_VERBOSITY=$(VERBOSITY) \
 +UVM_TIMEOUT=$(TIMEOUT) \
 $(SIM_ARGS)

###############################################################################
# Targets
###############################################################################
.PHONY: all check comp run regress regress_r2 cov clean help

all: comp run

check:
	@if [ -z "$(VCS_HOME)" ]; then echo "ERROR: VCS_HOME is not set"; exit 1; fi

comp: check
	vcs $(COMP_OPTS) $(SOURCES)

run:
	./simv -l $(UVM_TEST)_$(SEED).log +ntb_random_seed=$(SEED) +UVM_TESTNAME=$(UVM_TEST) $(RUN_OPTS) $(call COV_RUN,$(UVM_TEST))

# A test passes only when its log has "TEST PASSED".
regress: comp
	@failed=0; \
	for test in $(REGRESS_TESTS); do \
		log=$${test}_$(SEED).log; \
		./simv -l $$log +ntb_random_seed=$(SEED) +UVM_TESTNAME=$$test $(RUN_OPTS) $(call COV_RUN,$${test}) > /dev/null 2>&1; \
		if grep -q "TEST PASSED: $$test" $$log; then echo "PASSED  $$test"; \
		else echo "FAILED  $$test  (see $$log)"; failed=$$((failed + 1)); fi; \
	done; \
	echo "Seed $(SEED): $$failed of $(words $(REGRESS_TESTS)) tests failed"; \
	[ $$failed -eq 0 ]

regress_r2:
	@$(MAKE) --no-print-directory regress REGRESS_TESTS="$(strip $(R2_TESTS))"

# All runs since the last "make clean" are in simv.vdb.
cov:
	urg -dir simv.vdb -format both -report cov_report

clean:
	rm -rf simv simv.* cov_report csrc vc_hdrs.h ucli.key verdi_config_file ualink_dl_*.log vcs_compile.log

help:
	@echo "Targets:   comp  run  regress  regress_r2  cov  clean"
	@echo "Variables: UVM_TEST=<test>  SEED=<n>  VERBOSITY=UVM_LOW|UVM_MEDIUM|UVM_HIGH"
	@echo "           SIM_ARGS=\"<more simv arguments>\""
	@echo "           TL_MSG_IND=1   the TL transaction has the field msg_ind"
	@echo "           COV=1          collect line coverage of the class code (comp, run, regress)"
	@echo "Tests:     $(REGRESS_TESTS)"
	@echo "Release 2: $(R2_TESTS)"
