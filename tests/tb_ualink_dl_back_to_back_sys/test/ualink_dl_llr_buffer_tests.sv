`ifndef UALINK_DL_LLR_BUFFER_TESTS_SV
`define UALINK_DL_LLR_BUFFER_TESTS_SV

// ----------------------------------------------------------------------------
// Life of an entry of the Tx replay buffer: an unused reservation goes back, a payload
// that is ready has no number, and the number is given at the first transmission
// ----------------------------------------------------------------------------
class ualink_dl_reserve_commit_test extends ualink_dl_partner_base_test;
  `uvm_component_utils(ualink_dl_reserve_commit_test)

  protected ualink_dl_tx_ctrl       tx;
  protected ualink_dl_replay_buffer buffer;

  function new(string name = "ualink_dl_reserve_commit_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    int unsigned n;
    tx     = env.dl_a.tx_agent.tx_ctrl;
    buffer = tx.buffer;
    start_partner();
    #(cfg.tick_ps * 5 * 1ps);                       // look in the middle of a flit time

    expect_buffer("idle, slot being packed", ualink_dl_replay_buffer::NEXT_RESERVED, 0, 511);
    llr.wait_slots(20);
    expect_buffer("20 empty slots later",    ualink_dl_replay_buffer::NEXT_RESERVED, 0, 511);

    // one TL Flit while the RS keeps the next slots: ready, but not sent and no number
    llr.slot_a.block_next = 3;
    env.src_a.send_random();
    llr.wait_slots(1);
    expect_buffer("ready",                   ualink_dl_replay_buffer::NEXT_READY, 0, 511);
    n = env.rec_a.flits.size();
    llr.wait_slots(2);
    expect_buffer("ready, still blocked",    ualink_dl_replay_buffer::NEXT_READY, 0, 511);
    expect_count("flits sent in blocked slots", env.rec_a.flits.size() - n, 0);
    llr.wait_slots(1);
    expect_buffer("sent",                    ualink_dl_replay_buffer::NEXT_RESERVED, 1, 1);

    send_ack(1);
    expect_buffer("acknowledged",            ualink_dl_replay_buffer::NEXT_RESERVED, 0, 1);
  endtask

  protected function void expect_buffer(string what, ualink_dl_replay_buffer::next_state_e next,
                                        int unsigned n_out, bit [8:0] last_seq);
    if (buffer.next_state() != next) `uvm_error("DL_COUNT", {what, ": next entry is in the wrong state"})
    expect_count({what, ", outstanding"}, buffer.n_outstanding(), n_out);
    expect_count({what, ", free"},        buffer.n_free(), cfg.replay_depth - n_out - 1);
    expect_count({what, ", Tx_last_seq"}, tx.get_last_seq(), last_seq);
  endfunction
endclass: ualink_dl_reserve_commit_test

// ----------------------------------------------------------------------------
// Full buffer, depths 1, 4, 64 and 255. Without Acks exactly as many payload flits are
// sent as the buffer has entries, then only NOP Flits; an Ack for n flits allows n more.
// Afterwards normal traffic with a long delay.
// ----------------------------------------------------------------------------
class ualink_dl_buffer_full_test extends ualink_dl_partner_base_test;
  `uvm_component_utils(ualink_dl_buffer_full_test)

  function new(string name = "ualink_dl_buffer_full_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    int unsigned depths[4] = '{1, 4, 64, 255};
    foreach (depths[i]) begin
      set_depth(depths[i]);
      frozen_acks(depths[i]);
      long_delay(depths[i]);
    end
  endtask

  protected task frozen_acks(int unsigned depth);
    int unsigned n_tl = 10 * (depth + 5);
    int unsigned first;
    env.reinit();
    start_partner();
    first = env.rec_a.flits.size();
    repeat (n_tl) env.src_a.send_random();
    llr.wait_slots(depth + 30);
    expect_count($sformatf("depth %0d, payload flits without Ack", depth), n_payload(first), depth);
    expect_count($sformatf("depth %0d, outstanding", depth), outstanding(), depth);
    if (env.rec_a.flits[env.rec_a.flits.size() - 1].is_payload()) `uvm_error("DL_COUNT", "no NOP Flits while the buffer is full")
    send_ack(1);
    llr.wait_slots(20);
    expect_count($sformatf("depth %0d, payload flits after Ack 1", depth), n_payload(first), depth + 1);
    if (depth >= 4) begin
      send_ack(4);
      llr.wait_slots(20);
      expect_count($sformatf("depth %0d, payload flits after Ack 4", depth), n_payload(first), depth + 4);
    end
    partner.stop();                                    // the real Acks of B come through
    env.wait_idle();
    llr.watch_ab.enable = 1;
    llr.watch_ba.enable = 1;
  endtask

  protected task long_delay(int unsigned depth);
    env.reinit();
    llr.watch_ab.max_outstanding = 0;
    llr.cw_ab.delay_slots = 10;
    llr.cw_ba.delay_slots = 10;
    repeat (400) env.src_a.send_random();              // 41 DL Flits
    repeat (100) env.src_b.send_random();
    env.wait_idle();
    // one round trip is 24 flit times
    if (depth <= 4) expect_count($sformatf("depth %0d, most outstanding flits", depth), llr.watch_ab.max_outstanding, depth);
    else if (llr.watch_ab.max_outstanding < 20 || llr.watch_ab.max_outstanding > 26)
      `uvm_error("DL_COUNT", $sformatf("depth %0d: at most %0d flits outstanding, expected one round trip", depth, llr.watch_ab.max_outstanding))
    llr.cw_ab.delay_slots = 0;
    llr.cw_ba.delay_slots = 0;
  endtask

  protected function int unsigned n_payload(int unsigned first);
    n_payload = 0;
    for (int unsigned i = first; i < env.rec_a.flits.size(); i++)
      if (env.rec_a.flits[i].is_payload()) n_payload++;
  endfunction
endclass: ualink_dl_buffer_full_test

// ----------------------------------------------------------------------------
// The receiver consumes late: order is kept, the Ack does not wait for the consumption,
// and a fill level above the limit is reported without losing a flit
// ----------------------------------------------------------------------------
class ualink_dl_rx_buffer_test extends ualink_dl_llr_base_test;
  `uvm_component_utils(ualink_dl_rx_buffer_test)

  ualink_dl_tb_catcher catcher;

  function new(string name = "ualink_dl_rx_buffer_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void configure_test();
    super.configure_test();
    cfg.rx_consume_delay = 8;
    cfg.rx_buffer_level  = 10;
  endfunction

  virtual task traffic();
    ualink_dl_rx_replay_buffer rx = env.dl_b.rx_agent.rx_buffer;
    catcher             = ualink_dl_tb_catcher::type_id::create("catcher");
    catcher.expected_id = "DL_RXBUF";
    uvm_report_cb::add(null, catcher);

    llr.wait_up();
    env.src_a.send_random();
    llr.wait_slots(6);
    expect_count("flits in the buffer of B",     rx.used(), 1);
    expect_count("TL Flits delivered by then",   env.sb_ab.n_matched, 0);
    expect_count("payload flits acknowledged",   llr.watch_ab.n_acked_back, 1);
    env.wait_idle();
    expect_count("TL Flits delivered",           env.sb_ab.n_matched, 1);

    random_traffic(100, 1);
    env.wait_idle();
    if (rx.max_used < 7) `uvm_error("DL_COUNT", "the Rx replay buffer was never filled")
    expect_count("reports below the limit",      catcher.n_caught, 0);

    cfg.rx_consume_delay = 20;
    repeat (300) env.src_a.send_random();                // 31 DL Flits
    env.wait_idle();
    expect_count("reports above the limit",      catcher.n_caught, 1);
    if (rx.max_used <= 10) `uvm_error("DL_COUNT", "the limit was not exceeded")
  endtask

  virtual function void check_results();
    expect_count("TL Flits received by B", env.sb_ab.n_matched, env.src_a.n_sent);
    expect_count("TL Flits received by A", env.sb_ba.n_matched, env.src_b.n_sent);
  endfunction
endclass: ualink_dl_rx_buffer_test

`endif // UALINK_DL_LLR_BUFFER_TESTS_SV
