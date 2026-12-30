`ifndef UALINK_DL_LINK_TESTS_SV
`define UALINK_DL_LINK_TESTS_SV

// ----------------------------------------------------------------------------
// Bring-up (spec 6.7.1): ten NOP Flits sent AND two consecutive DL Flits received
// ----------------------------------------------------------------------------
class ualink_dl_link_up_test extends ualink_dl_llr_base_test;
  `uvm_component_utils(ualink_dl_link_up_test)

  function new(string name = "ualink_dl_link_up_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void configure_test();
    super.configure_test();
    cfg.auto_enable = 0;
  endfunction

  virtual task traffic();
    int unsigned n;

    // not enabled: both stay in DL Idle and send nothing
    env.src_a.send_random();
    llr.wait_slots(30);
    expect_state("not enabled", 0, UALINK_DL_IDLE);
    expect_state("not enabled", 1, UALINK_DL_IDLE);
    expect_count("flits sent by A before the enable", env.rec_a.flits.size(), 0);

    // only A enabled: ten NOP Flits are not enough, because nothing is received
    env.dl_a.enable();
    llr.wait_slots(30);
    expect_state("partner not enabled", 0, UALINK_DL_NOP);
    if (env.rec_a.flits.size() < 25) `uvm_error("DL_COUNT", "A does not send NOP Flits in DL NOP")

    // B enabled, but a control flit follows every flit of B: never two in a row
    llr.slot_b.block_every = 2;
    env.dl_b.enable();
    llr.wait_slots(40);
    expect_state("no two consecutive flits", 0, UALINK_DL_NOP);
    expect_state("A sends without a gap",    1, UALINK_DL_UP);
    foreach (env.rec_a.flits[i])
      if (env.rec_a.flits[i].is_payload()) `uvm_error("DL_STATE", "A sent payload before DL Up")

    llr.slot_b.block_every = 0;
    llr.wait_state(0, UALINK_DL_UP, 10);
    expect_change("bring-up", 0, UALINK_DL_NOP, UALINK_DL_UP, UALINK_DL_WHY_FLITS);
    env.wait_idle();
    expect_count("TL Flits that waited for DL Up", env.sb_ab.n_matched, 1);

    // both together: DL Up after exactly ten NOP Flits
    n = env.rec_a.flits.size();
    env.reinit();
    llr.enable_both();
    while (llr.state(0) != UALINK_DL_UP && env.rec_a.flits.size() < n + 50) #(cfg.tick_ps * 1ps);
    // the flit of the slot in which DL Up begins is already sent
    expect_count("NOP Flits before DL Up", env.rec_a.flits.size() - n - 1, 10);
    llr.wait_up();
    random_traffic(5);
  endtask
endclass: ualink_dl_link_up_test

// ----------------------------------------------------------------------------
// DL Up ends after an error containment event and after four consecutive control
// flits, not after three
// ----------------------------------------------------------------------------
class ualink_dl_link_down_test extends ualink_dl_llr_base_test;
  `uvm_component_utils(ualink_dl_link_down_test)

  function new(string name = "ualink_dl_link_down_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    llr.wait_up();
    for (int b = 0; b < 2; b++) begin
      ualink_dl_tb_slot_info slot = b ? llr.slot_b : llr.slot_a;

      random_traffic(3);
      slot.block_next = 3;
      llr.wait_slots(10);
      expect_state("three control flits", !b, UALINK_DL_UP);

      // two groups of three with one DL Flit in between
      slot.block_next = 3;
      llr.wait_slots(4);
      slot.block_next = 3;
      llr.wait_slots(10);
      expect_state("three, a DL Flit, three", !b, UALINK_DL_UP);
      env.wait_idle();

      slot.block_next = 4;
      llr.wait_state(!b, UALINK_DL_IDLE, 10);
      expect_change("four control flits", !b, UALINK_DL_UP, UALINK_DL_IDLE, UALINK_DL_WHY_CTRL_FLITS);
      restart_link("four control flits");

      env.wait_idle();
      if (b) env.dl_b.error_containment();
      else   env.dl_a.error_containment();
      llr.wait_slots(2);
      expect_change("error containment", b, UALINK_DL_UP, UALINK_DL_IDLE, UALINK_DL_WHY_CONTAINMENT);
      expect_state("partner, before four control flits", !b, UALINK_DL_UP);
      llr.wait_state(!b, UALINK_DL_IDLE, 10);
      expect_change("partner", !b, UALINK_DL_UP, UALINK_DL_IDLE, UALINK_DL_WHY_CTRL_FLITS);
      restart_link("error containment");
    end
  endtask

  // Without a new enable the link stays down. After it the numbers start at 1 again.
  protected task restart_link(string what);
    int unsigned         n;
    ualink_dl_flit_hdr_t hdr;
    ualink_dl_cmd_hdr_t  cmd;
    llr.wait_quiet();
    llr.wait_slots(30);
    expect_state({what, ", no enable"}, 0, UALINK_DL_IDLE);
    expect_state({what, ", no enable"}, 1, UALINK_DL_IDLE);
    n = env.rec_a.flits.size();
    llr.enable_both();
    llr.wait_up();
    env.src_a.send_random();
    env.wait_idle();
    while (n < env.rec_a.flits.size() && !env.rec_a.flits[n].is_payload()) n++;
    if (n == env.rec_a.flits.size()) begin
      `uvm_error("DL_COUNT", {what, ": no payload after the restart"})
      return;
    end
    hdr = env.rec_a.flits[n].get_hdr();
    cmd = env.rec_a.flits[n].get_cmd_hdr();
    expect_count({what, ", first number after the restart"},
                 env.rec_a.flits[n].is_command() ? cmd.seq_lo : hdr.seq_no, 1);
  endtask
endclass: ualink_dl_link_down_test

// ----------------------------------------------------------------------------
// Local and remote faults in every state
// ----------------------------------------------------------------------------
class ualink_dl_link_fault_test extends ualink_dl_llr_base_test;
  `uvm_component_utils(ualink_dl_link_fault_test)

  function new(string name = "ualink_dl_link_fault_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    for (int b = 0; b < 2; b++) begin
      llr.wait_up();
      random_traffic(3);
      fault("fault in DL Up", b, UALINK_DL_UP);

      fault("fault in DL Idle", b, UALINK_DL_IDLE);

      llr.enable_both();
      llr.wait_state(0, UALINK_DL_NOP, 10);
      env.src_a.send_random();                    // waits for DL Up and must not get lost
      fault("fault in DL NOP", b, UALINK_DL_NOP);

      // a fault that comes and goes within one flit time
      llr.enable_both();
      llr.wait_up();
      env.wait_idle();
      llr.local_fault(b);
      llr.clear_fault();
      llr.wait_slots(2);
      expect_change("short fault", 0, UALINK_DL_FAULT, UALINK_DL_IDLE, UALINK_DL_WHY_NO_FAULT);
      expect_change("short fault", 1, UALINK_DL_FAULT, UALINK_DL_IDLE, UALINK_DL_WHY_NO_FAULT);

      llr.wait_quiet();
      llr.enable_both();
      llr.wait_up();
      random_traffic(3);
      env.wait_idle();
    end
  endtask

  protected task fault(string what, bit b, ualink_dl_state_e from_state);
    int unsigned n;
    expect_state(what, 0, from_state);
    llr.local_fault(b);
    llr.wait_slots(2);
    expect_change(what, b,  from_state, UALINK_DL_FAULT, UALINK_DL_WHY_LOCAL_FAULT);
    expect_change(what, !b, from_state, UALINK_DL_FAULT, UALINK_DL_WHY_REMOTE_FAULT);
    n = env.rec_a.flits.size();
    llr.wait_slots(20);
    expect_state({what, ", fault stays"}, 0, UALINK_DL_FAULT);
    expect_state({what, ", fault stays"}, 1, UALINK_DL_FAULT);
    expect_count({what, ", flits sent in DL Fault"}, env.rec_a.flits.size() - n, 0);
    llr.clear_fault();
    llr.wait_quiet();
  endtask
endclass: ualink_dl_link_fault_test

// ----------------------------------------------------------------------------
// Link down in the middle of traffic at a random time and end, with old flits still on
// the link. After the restart the traffic is correct again and nothing old arrives.
// ----------------------------------------------------------------------------
class ualink_dl_link_restart_test extends ualink_dl_llr_base_test;
  `uvm_component_utils(ualink_dl_link_restart_test)

  function new(string name = "ualink_dl_link_restart_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    int unsigned n_down = 0;
    repeat (20) begin
      llr.cw_ab.delay_slots = $urandom_range(10, 0);
      llr.cw_ba.delay_slots = $urandom_range(10, 0);
      llr.wait_up();
      fork
        random_traffic(20);
        begin
          #($urandom_range(300, 20) * cfg.tick_ps * 1ps);
          randcase
            1: env.dl_a.error_containment();
            1: env.dl_b.error_containment();
            1: llr.slot_a.block_next = 4;
            1: llr.slot_b.block_next = 4;
            1: begin
              llr.local_fault($urandom_range(1, 0));
              llr.clear_fault();
            end
          endcase
        end
      join
      llr.wait_quiet();
      n_down++;
      llr.enable_both();
    end
    llr.wait_up();
    random_traffic(10);
    env.wait_idle();
    `uvm_info("DL_COUNT", $sformatf("%0d link downs, %0d + %0d TL Flits lost with them", n_down,
                                    env.sb_ab.n_lost, env.sb_ba.n_lost), UVM_LOW)
    if (env.sb_ab.n_lost + env.sb_ba.n_lost == 0) `uvm_error("DL_COUNT", "no link down happened during traffic")
  endtask

  virtual function void check_results();
    expect_count("TL Flits A to B, delivered or lost with the link", env.sb_ab.n_matched + env.sb_ab.n_lost, env.src_a.n_sent);
    expect_count("TL Flits B to A, delivered or lost with the link", env.sb_ba.n_matched + env.sb_ba.n_lost, env.src_b.n_sent);
    // The DL may count more, because it does not know what arrived without an Ack.
    if (env.dl_a.slot_engine.n_lost < env.sb_ab.n_lost || env.dl_b.slot_engine.n_lost < env.sb_ba.n_lost)
      `uvm_error("DL_COUNT", $sformatf("lost TL Flits reported by the DL: %0d and %0d, but %0d and %0d are missing",
                                       env.dl_a.slot_engine.n_lost, env.dl_b.slot_engine.n_lost,
                                       env.sb_ab.n_lost, env.sb_ba.n_lost))
  endfunction
endclass: ualink_dl_link_restart_test

`endif // UALINK_DL_LINK_TESTS_SV
