`ifndef UALINK_DL_LLR_RECOVERY_TESTS_SV
`define UALINK_DL_LLR_RECOVERY_TESTS_SV

// ----------------------------------------------------------------------------
// Several errors in one recovery: the first replayed flit has an error up to three times
// in a row. Only Rx_replay_limit helps then.
// ----------------------------------------------------------------------------
class ualink_dl_replay_first_lost_test extends ualink_dl_replay_base_test;
  `uvm_component_utils(ualink_dl_replay_first_lost_test)

  function new(string name = "ualink_dl_replay_first_lost_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    int unsigned n;
    llr.wait_up();
    llr.cw_ab.corrupt_op = 3'b001;
    for (int unsigned k = 1; k <= 3; k++) begin
      set_delay($urandom_range(6, 0));
      n = env.dl_b.rx_agent.rx_ctrl.n_limit;
      llr.cw_ab.corrupt_op_next = k;
      burst(10);
      llr.cw_ab.corrupt_next(1, $urandom_range(6, 1));
      env.wait_idle();
      expect_count("disturbed replays left", llr.cw_ab.corrupt_op_next, 0);
      if (env.dl_b.rx_agent.rx_ctrl.n_limit == n) `uvm_error("DL_COUNT", "the limit was not reached")
      llr.wait_slots(30);
    end
  endtask
endclass: ualink_dl_replay_first_lost_test

// ----------------------------------------------------------------------------
// 1 to 20 CRC errors in a row. From 7 on the receiver must not trust the three low bits
// of a number any more (Rx_ambiguous) and waits for an Explicit Flit.
// ----------------------------------------------------------------------------
class ualink_dl_crc_burst_test extends ualink_dl_replay_base_test;
  `uvm_component_utils(ualink_dl_crc_burst_test)

  protected bit m_ambiguous;

  function new(string name = "ualink_dl_crc_burst_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    llr.wait_up();
    for (int unsigned n = 1; n <= 20; n++) begin
      m_ambiguous = 0;
      burst(35);
      llr.cw_ab.corrupt_next(n, $urandom_range(8, 2));
      fork
        begin
          fork
            watch_state();
          join_none
          env.wait_idle();
          disable fork;
        end
      join
      if (m_ambiguous != (n >= 7)) `uvm_error("DL_COUNT", $sformatf("%0d CRC errors in a row: Rx_ambiguous was %0b", n, m_ambiguous))
      llr.wait_slots(20);
    end
  endtask

  protected task watch_state();
    forever begin
      llr.wait_slots(1);
      if (env.dl_b.rx_agent.rx_ctrl.is_ambiguous()) m_ambiguous = 1;
    end
  endtask
endclass: ualink_dl_crc_burst_test

// ----------------------------------------------------------------------------
// 1 to 7 flits in a row that the receiver does not see at all. More cannot always be
// found with the three low bits of the number. Where the numbers wrap from 511 to 1 the
// limit is 6, because 0 is not used: after 504, number 1 looks like 505. That is a limit
// of the protocol (6.6.4.1), so the 7 are only tested away from the wrap.
// ----------------------------------------------------------------------------
class ualink_dl_silent_loss_test extends ualink_dl_replay_base_test;
  `uvm_component_utils(ualink_dl_silent_loss_test)

  function new(string name = "ualink_dl_silent_loss_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    llr.wait_up();
    for (int unsigned n = 1; n <= 7; n++) begin
      if (n == 7) begin
        env.reinit();                                // numbers start at 1 again
        llr.cw_ab.lose_cw.delete();
        llr.wait_up();
      end
      for (int unsigned start = 1; start <= 7; start++) begin
        set_delay($urandom_range(4, 0));
        burst(20);
        llr.cw_ab.lose_next(n, start);
        env.wait_idle();
        llr.wait_slots(15);
      end
    end
    expect_count("Rx replay states", n_entries(), 49);
  endtask
endclass: ualink_dl_silent_loss_test

// ----------------------------------------------------------------------------
// Ack timeout: N flit times after the oldest flit was sent the link goes down, and no
// flit is sent any more. An Ack that removes a flit starts the time again, a repeated
// Ack or a replay does not.
// ----------------------------------------------------------------------------
class ualink_dl_ack_timeout_test extends ualink_dl_request_base_test;
  `uvm_component_utils(ualink_dl_ack_timeout_test)

  localparam int unsigned N = 60;

  function new(string name = "ualink_dl_ack_timeout_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void configure_test();
    super.configure_test();
    cfg.ack_time_out = N;
  endfunction

  virtual task traffic();
    int unsigned first;
    // nothing outstanding: no timeout
    llr.wait_up();
    start_partner();
    llr.wait_slots(3 * N);
    expect_state("nothing outstanding", 0, UALINK_DL_UP);

    first = env.rec_a.flits.size();
    env.src_a.send_random();
    llr.wait_slots(N + 10);
    expect_down("no Ack", first, 1);

    // a replay does not stop the time
    recover();
    first = env.rec_a.flits.size();
    env.src_a.send_random();
    llr.wait_slots(N / 2);
    request(1);
    llr.wait_slots(N / 2 + 10);
    expect_down("replay without Ack", first, 1);

    // two flits, an Ack for the first one
    recover();
    send_payload(2);
    llr.wait_slots(N / 2);
    first = env.rec_a.flits.size();
    partner.set_idle(511, 1);
    llr.wait_slots(N / 2 + 10);
    expect_state("Ack 1 in time", 0, UALINK_DL_UP);
    llr.wait_slots(N / 2);
    expect_change("no Ack 2", 0, UALINK_DL_UP, UALINK_DL_IDLE, UALINK_DL_WHY_ACK_TIMEOUT);
    recover();
    finish();
  endtask

  // The payload flit goes out in slot 0 and the link is down in slot N: it is followed
  // by N - 1 flits.
  protected function void expect_down(string what, int unsigned first, int unsigned n_payload);
    int unsigned at = first;
    expect_change(what, 0, UALINK_DL_UP, UALINK_DL_IDLE, UALINK_DL_WHY_ACK_TIMEOUT);
    while (at < env.rec_a.flits.size() && !env.rec_a.flits[at].is_payload()) at++;
    expect_count({what, ", flits after the payload"}, env.rec_a.flits.size() - at - 1, N - 1);
  endfunction

  protected task recover();
    partner.stop();
    llr.wait_quiet();                              // B followed
    expect_change("partner", 1, UALINK_DL_UP, UALINK_DL_IDLE, UALINK_DL_WHY_CTRL_FLITS);
    llr.enable_both();
    start_partner();
  endtask
endclass: ualink_dl_ack_timeout_test

// The default of the specification: 1 ms, 156250 flit times at 800G
class ualink_dl_ack_timeout_default_test extends ualink_dl_partner_base_test;
  `uvm_component_utils(ualink_dl_ack_timeout_default_test)

  function new(string name = "ualink_dl_ack_timeout_default_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    realtime sent, down;
    start_partner();
    env.src_a.send_random();
    while (outstanding() == 0) #(cfg.tick_ps * 1ps);
    sent = $realtime;
    llr.wait_slots(156200);
    expect_state("shortly before", 0, UALINK_DL_UP);
    while (llr.state(0) == UALINK_DL_UP && $realtime < sent + 1.1ms) #(cfg.tick_ps * 1ps);
    down = $realtime;
    if (down - sent < 0.99999ms || down - sent > 1.00001ms)
      `uvm_error("DL_COUNT", $sformatf("link down after %0t, expected 1 ms", down - sent))
    expect_change("no Ack", 0, UALINK_DL_UP, UALINK_DL_IDLE, UALINK_DL_WHY_ACK_TIMEOUT);
    partner.stop();
    llr.wait_quiet();
  endtask
endclass: ualink_dl_ack_timeout_default_test

// ----------------------------------------------------------------------------
// The link goes down, or the test calls reinit(), while a recovery is running. Nothing
// of it may be left in the next session.
// ----------------------------------------------------------------------------
class ualink_dl_reset_in_replay_test extends ualink_dl_replay_base_test;
  `uvm_component_utils(ualink_dl_reset_in_replay_test)

  function new(string name = "ualink_dl_reset_in_replay_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    int unsigned hits = 0;
    for (int unsigned k = 0; k < 40; k++) begin
      set_delay($urandom_range(5, 0));
      llr.wait_up();
      burst(30);
      repeat (100) env.src_b.send_random();
      llr.cw_ab.corrupt_next((k >= 20) ? 12 : 1, 5);
      llr.wait_slots($urandom_range(30, 8));
      if (env.dl_a.tx_agent.tx_ctrl.is_replaying() || env.dl_b.rx_agent.rx_ctrl.is_in_replay()) hits++;
      case (k % 4)
        0: env.dl_a.error_containment();
        1: env.dl_b.error_containment();
        2: begin
          llr.local_fault(k[2]);
          llr.wait_slots(2);
          llr.clear_fault();
        end
        3: begin
          env.reinit();
          env.sb_ab.clear_expected();
          env.sb_ba.clear_expected();
        end
      endcase
      if (k % 4 != 3) begin
        llr.wait_quiet();
        if (!env.dl_a.rx_agent.rx_ctrl.is_default() || !env.dl_b.rx_agent.rx_ctrl.is_default())
          `uvm_error("DL_COUNT", "a receive register has not its default value after the link down")
        llr.enable_both();
      end
      llr.wait_up();
      random_traffic(5);
      env.wait_idle();
    end
    if (hits < 10) `uvm_error("DL_COUNT", $sformatf("only %0d of 40 resets came during a recovery", hits))
  endtask

  virtual function void check_results();
  endfunction
endclass: ualink_dl_reset_in_replay_test

// ----------------------------------------------------------------------------
// Random CRC errors in both directions, with random traffic, blocked slots, delays and
// group sizes. The delay stays at 4 flit times and the error rate at 10%: the rules of
// the specification for Rx_replay_limit can accept a wrong flit with long delays and many
// errors (Q1), and this test is not about that.
// ----------------------------------------------------------------------------
class ualink_dl_random_errors_test extends ualink_dl_replay_base_test;
  `uvm_component_utils(ualink_dl_random_errors_test)

  function new(string name = "ualink_dl_random_errors_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void configure_test();
    super.configure_test();
    cfg.replay_depth = $urandom_range(255, 8);
  endfunction

  virtual task traffic();
    repeat (4) begin
      llr.cw_ab.corrupt_rate = 0;
      llr.cw_ba.corrupt_rate = 0;
      llr.wait_slots(20);
      env.wait_idle();
      env.reinit();
      llr.set_interleave(1 << $urandom_range(2, 0));
      llr.cw_ab.delay_slots  = $urandom_range(4, 0);
      llr.cw_ba.delay_slots  = $urandom_range(4, 0);
      llr.slot_a.block_every = $urandom_range(1, 0) ? $urandom_range(40, 10) : 0;
      llr.slot_b.block_every = $urandom_range(1, 0) ? $urandom_range(40, 10) : 0;
      llr.wait_up();
      llr.cw_ab.corrupt_rate = $urandom_range(100, 0);
      llr.cw_ba.corrupt_rate = $urandom_range(100, 0);
      random_traffic(300, 2);
    end
    llr.cw_ab.corrupt_rate = 0;
    llr.cw_ba.corrupt_rate = 0;
    env.wait_idle();
    `uvm_info("DL_COUNT", $sformatf("%0d + %0d CRC errors, %0d + %0d replays", llr.cw_ab.n_corrupted,
                                    llr.cw_ba.n_corrupted, n_replays(0), n_replays(1)), UVM_LOW)
  endtask
endclass: ualink_dl_random_errors_test

`endif // UALINK_DL_LLR_RECOVERY_TESTS_SV
