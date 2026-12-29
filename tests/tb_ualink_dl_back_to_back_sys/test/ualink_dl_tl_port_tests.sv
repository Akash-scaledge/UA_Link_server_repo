`ifndef UALINK_DL_TL_PORT_TESTS_SV
`define UALINK_DL_TL_PORT_TESTS_SV

// ----------------------------------------------------------------------------
// tl_put_export: the DL refuses TL Flits before DL Up, during a replay, while the Tx
// replay buffer is full, and after link down. It takes them again afterwards.
// ----------------------------------------------------------------------------
class ualink_dl_tl_refuse_test extends ualink_dl_request_base_test;
  `uvm_component_utils(ualink_dl_tl_refuse_test)

  function new(string name = "ualink_dl_tl_refuse_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void configure_test();
    super.configure_test();
    cfg.replay_depth = 6;
    cfg.auto_enable  = 0;
  endfunction

  virtual task traffic();
    int unsigned n;
    env.src_a.put_dl = env.dl_a;
    fork
      forever begin
        env.src_a.offer();
        #(cfg.tick_ps * 1ps);
      end
    join_none

    repeat (200) env.src_a.send_random();
    llr.wait_slots(20);
    expect_count("taken in DL Idle", env.src_a.n_sent, 0);
    llr.enable_both();
    llr.wait_state(0, UALINK_DL_NOP);
    expect_count("taken in DL NOP", env.src_a.n_sent, 0);

    // No Ack: 6 payload flits hold 58 TL Flits and 14 of 16 sectors of one more. The
    // input stage holds up to 4 more.
    start_partner();
    llr.wait_slots(40);
    n = env.src_a.n_sent;
    if (n < 59 || n > 63) `uvm_error("DL_COUNT", $sformatf("%0d TL Flits taken with a full buffer, expected 59 to 63", n))
    expect_count("outstanding", outstanding(), 6);
    llr.wait_slots(40);
    expect_count("taken while the buffer stays full", env.src_a.n_sent, n);

    // An Ack for one flit makes room for one payload flit, 9 or 10 TL Flits.
    partner.set_idle(511, 1);
    llr.wait_slots(20);
    if (env.src_a.n_sent - n < 9 || env.src_a.n_sent - n > 10)
      `uvm_error("DL_COUNT", $sformatf("%0d TL Flits taken after the Ack, expected 9 or 10", env.src_a.n_sent - n))

    // Acks for all but one, and a replay of the last one at once: nothing during it
    partner.set_idle(511, 7);
    llr.wait_slots(3);
    llr.slot_a.block_next = 30;                     // the replay cannot go on
    llr.wait_slots(1);
    request(8);
    llr.wait_slots(4);
    if (!env.dl_a.tx_agent.tx_ctrl.is_replaying()) `uvm_error("DL_COUNT", "no replay")
    n = env.src_a.n_sent;
    llr.wait_slots(20);
    expect_count("taken during the replay", env.src_a.n_sent, n);
    llr.wait_slots(20);
    if (env.src_a.n_sent == n) `uvm_error("DL_COUNT", "nothing taken after the replay")

    // link down
    env.dl_a.error_containment();
    llr.wait_slots(2);
    n = env.src_a.n_sent;
    llr.wait_slots(20);
    expect_count("taken after link down", env.src_a.n_sent, n);
    partner.stop();
    llr.wait_quiet();
    llr.enable_both();
    while (env.src_a.put_q.size() > 0) llr.wait_slots(1);
    env.wait_idle();
    expect_count("all TL Flits taken", env.src_a.n_sent, 200);
    disable fork;
  endtask
endclass: ualink_dl_tl_refuse_test

// ----------------------------------------------------------------------------
// Traffic through tl_put_export with random CRC errors: no TL Flit is lost, and with a
// free link the port is no slower than the queue: every flit time carries payload.
// ----------------------------------------------------------------------------
class ualink_dl_tl_refuse_traffic_test extends ualink_dl_replay_base_test;
  `uvm_component_utils(ualink_dl_tl_refuse_traffic_test)

  function new(string name = "ualink_dl_tl_refuse_traffic_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  // Nothing may be taken outside DL Up, during a replay, or while all entries are used.
  protected function void offer(ualink_dl_dummy_tl_src src, ualink_dl_env dl);
    ualink_dl_tx_ctrl tx     = dl.tx_agent.tx_ctrl;
    bit               closed = !dl.is_link_up() || tx.is_replaying() || tx.n_outstanding() == cfg.replay_depth;
    int unsigned      n      = src.n_sent;
    src.offer();
    if (closed && src.n_sent != n) `uvm_error("DL_COUNT", {"TL Flit taken while the DL has no place for it: ", dl.get_name()})
  endfunction

  virtual function void configure_test();
    super.configure_test();
    cfg.replay_depth = $urandom_range(16, 8);
  endfunction

  virtual task traffic();
    int unsigned first, last, n;
    env.src_a.put_dl = env.dl_a;
    env.src_b.put_dl = env.dl_b;
    fork
      forever begin
        offer(env.src_a, env.dl_a);
        offer(env.src_b, env.dl_b);
        #(cfg.tick_ps * 1ps / 2);
      end
    join_none

    // full rate
    llr.wait_up();
    first = env.rec_a.flits.size();
    burst(50);
    drain();
    n = 0;
    for (int unsigned i = first; i < env.rec_a.flits.size(); i++)
      if (env.rec_a.flits[i].is_payload()) begin
        if (n == 0) first = i;
        last = i;
        n++;
      end
    expect_count("flit times for the full DL Flits", last - first + 1, n);
    if (n > 52) `uvm_error("DL_COUNT", $sformatf("%0d payload flits for 500 TL Flits", n))

    // errors
    set_delay($urandom_range(4, 0));
    llr.cw_ab.corrupt_rate = 40;
    llr.cw_ba.corrupt_rate = 40;
    random_traffic(300, 1);
    drain();
    // One TL Flit at a time: the input stage is empty when the DL has no place, so only the
    // refusal keeps a TL Flit out.
    set_delay(5);
    repeat (600) begin
      env.src_a.send_random();
      env.src_b.send_random();
      #($urandom_range(12, 4) * cfg.tick_ps * 1ps);
    end
    drain();
    llr.cw_ab.corrupt_rate = 0;
    llr.cw_ba.corrupt_rate = 0;
    env.wait_idle();
    if (n_replays() == 0) `uvm_error("DL_COUNT", "no replay")
    if (env.src_a.n_refused == 0) `uvm_error("DL_COUNT", "no TL Flit was refused")
    disable fork;
  endtask

  protected task drain();
    while (env.src_a.put_q.size() > 0 || env.src_b.put_q.size() > 0) llr.wait_slots(1);
    env.wait_idle();
  endtask
endclass: ualink_dl_tl_refuse_traffic_test

// ----------------------------------------------------------------------------
// tl_tx_export, as with the TL of today: it cannot refuse, so everything waits in
// tl_in_fifo during a long replay and nothing is lost.
// ----------------------------------------------------------------------------
class ualink_dl_tl_queue_test extends ualink_dl_replay_base_test;
  `uvm_component_utils(ualink_dl_tl_queue_test)

  function new(string name = "ualink_dl_tl_queue_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    set_delay(10);
    llr.wait_up();
    burst(5);
    llr.cw_ab.corrupt_next(1, 2);
    while (!env.dl_a.tx_agent.tx_ctrl.is_replaying()) llr.wait_slots(1);
    burst(80);
    env.wait_idle();
    if (env.dl_a.tx_agent.max_tl_in_level < 700) `uvm_error("DL_COUNT", "the queue was not used")
    expect_count("replays", n_replays(), 1);
  endtask
endclass: ualink_dl_tl_queue_test

`endif // UALINK_DL_TL_PORT_TESTS_SV
