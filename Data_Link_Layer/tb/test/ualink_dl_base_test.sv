`ifndef UALINK_DL_BASE_TEST_SV
`define UALINK_DL_BASE_TEST_SV

// ----------------------------------------------------------------------------
// Base test: builds the bench, runs traffic(), waits until both ends are idle,
// runs check_results(), and prints TEST PASSED or TEST FAILED.
// ----------------------------------------------------------------------------
class ualink_dl_base_test extends uvm_test;

  `uvm_component_utils(ualink_dl_base_test)

  ualink_dl_back_to_back_env env;
  ualink_dl_config           cfg;       // used by both endpoints

  protected bit              m_completed;   // run_phase reached its end

  function new(string name = "ualink_dl_base_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    cfg = ualink_dl_config::type_id::create("cfg");
    configure_test();
    uvm_config_db#(ualink_dl_config)::set(this, "env.dl_*", "cfg", cfg);
    env = ualink_dl_back_to_back_env::type_id::create("env", this);
  endfunction

  // For derived tests: change cfg or set factory overrides
  virtual function void configure_test();
  endfunction

  virtual task run_phase(uvm_phase phase);
    phase.raise_objection(this, "DL traffic");
    #10ns;
    traffic();
    env.wait_idle();
    check_results();
    m_completed = 1;
    phase.drop_objection(this, "DL traffic");
  endtask

  virtual task traffic();
  endtask

  virtual function void check_results();
  endfunction

  // TL Flit with byte i = first + i
  virtual function bit [511:0] ramp(int unsigned first = 0);
    for (int i = 0; i < 64; i++) ramp[8*i +: 8] = 8'(first + i);
  endfunction

  virtual function void expect_count(string what, int unsigned actual, int unsigned expected);
    if (actual != expected)
      `uvm_error("DL_COUNT", $sformatf("%s: %0d, expected %0d", what, actual, expected))
  endfunction

  // Without this, a run that ends before any traffic would count as passed.
  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (!m_completed) `uvm_error("DL_TEST", "the test ended before run_phase was complete")
  endfunction

  virtual function void report_phase(uvm_phase phase);
    uvm_report_server server = uvm_report_server::get_server();
    int n_errors;
    super.report_phase(phase);
    n_errors = server.get_severity_count(UVM_ERROR) + server.get_severity_count(UVM_FATAL);
    if (n_errors == 0) `uvm_info("DL_TEST", {"TEST PASSED: ", get_type_name()}, UVM_NONE)
    else               `uvm_info("DL_TEST", $sformatf("TEST FAILED: %s, %0d errors", get_type_name(), n_errors), UVM_NONE)
  endfunction

endclass: ualink_dl_base_test

`endif // UALINK_DL_BASE_TEST_SV
