`ifndef UALINK_DL_LLR_BASE_TEST_SV
`define UALINK_DL_LLR_BASE_TEST_SV

// ----------------------------------------------------------------------------
// Base of the Release 2 tests: the same flow as ualink_dl_base_test, with
// cfg.llr_enable = 1 and the codeword link model.
// ----------------------------------------------------------------------------
class ualink_dl_llr_base_test extends ualink_dl_base_test;

  `uvm_component_utils(ualink_dl_llr_base_test)

  ualink_dl_llr_env llr;            // the same object as env

  function new(string name = "ualink_dl_llr_base_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    set_type_override_by_type(ualink_dl_back_to_back_env::get_type(), ualink_dl_llr_env::get_type());
    set_type_override_by_type(ualink_dl_tb_link::get_type(), ualink_dl_tb_cw_link::get_type());
    super.build_phase(phase);
    if (!$cast(llr, env)) `uvm_fatal("DL_TEST", "env is not ualink_dl_llr_env")
  endfunction

  virtual function void configure_test();
    cfg.llr_enable       = 1;
    cfg.tl_in_warn_level = 1000;    // TL Flits wait for DL Up on purpose
    cfg.tl_in_error_level = 100000;
  endfunction

  virtual function void end_of_elaboration_phase(uvm_phase phase);
    super.end_of_elaboration_phase(phase);
    llr.watch_ab.depth = cfg.replay_depth;
    llr.watch_ba.depth = cfg.replay_depth;
  endfunction

  // Only while no payload flit is outstanding
  virtual function void set_depth(int unsigned depth);
    cfg.replay_depth   = depth;
    llr.watch_ab.depth = depth;
    llr.watch_ba.depth = depth;
  endfunction

  // Traffic in both directions with random pauses
  virtual task random_traffic(int unsigned bursts, int unsigned max_pause_slots = 3);
    repeat (bursts) begin
      repeat ($urandom_range(16, 0)) env.src_a.send_random();
      repeat ($urandom_range(16, 0)) env.src_b.send_random();
      #($urandom_range(10*max_pause_slots, 0) * cfg.tick_ps * 1ps);
    end
  endtask

  virtual function void expect_state(string what, bit b, ualink_dl_state_e s);
    if (llr.state(b) != s)
      `uvm_error("DL_STATE", $sformatf("%s: DL %s is in %s, expected %s", what, b ? "B" : "A",
                                       llr.state_name(llr.state(b)), llr.state_name(s)))
  endfunction

  // The last state change of one endpoint
  virtual function void expect_change(string what, bit b, ualink_dl_state_e from_state,
                                      ualink_dl_state_e to_state, ualink_dl_link_reason_e reason);
    ualink_dl_tb_status_rec rec = b ? llr.stat_b : llr.stat_a;
    ualink_dl_link_status   s;
    if (rec.changes.size() == 0) begin
      `uvm_error("DL_STATE", {what, ": no state change"})
      return;
    end
    s = rec.changes[$];
    if (s.from_state != from_state || s.to_state != to_state || s.reason != reason)
      `uvm_error("DL_STATE", $sformatf("%s: last change of DL %s is %s, expected %s -> %s, %s", what, b ? "B" : "A",
                                       s.convert2string(), from_state.name(), to_state.name(), reason.name()))
  endfunction

endclass: ualink_dl_llr_base_test

`endif // UALINK_DL_LLR_BASE_TEST_SV
