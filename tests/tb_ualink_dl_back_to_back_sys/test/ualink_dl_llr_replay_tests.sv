`ifndef UALINK_DL_LLR_REPLAY_TESTS_SV
`define UALINK_DL_LLR_REPLAY_TESTS_SV

// ----------------------------------------------------------------------------
// Bases of the replay tests. The scoreboards check that every TL Flit arrives once and
// in order, ualink_dl_llr_checker checks every flit that is sent. The Ack watcher is only
// valid on links without errors, so it is off.
// ----------------------------------------------------------------------------
class ualink_dl_replay_base_test extends ualink_dl_llr_base_test;
  `uvm_component_utils(ualink_dl_replay_base_test)

  function new(string name = "ualink_dl_replay_base_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void end_of_elaboration_phase(uvm_phase phase);
    super.end_of_elaboration_phase(phase);
    llr.watch_ab.enable = 0;
    llr.watch_ba.enable = 0;
  endfunction

  virtual function void set_delay(int unsigned slots);
    llr.cw_ab.delay_slots = slots;
    llr.cw_ba.delay_slots = slots;
  endfunction

  // n DL Flits full of TL data from A
  virtual task burst(int unsigned n);
    repeat (n * 10) env.src_a.send_random();
  endtask

  virtual function int unsigned n_replays(bit b = 0);
    ualink_dl_env d = llr.dl(b);
    return d.tx_agent.tx_ctrl.n_replays;
  endfunction

  virtual function int unsigned n_entries(bit b = 1);       // into the Rx replay state
    ualink_dl_env d = llr.dl(b);
    return d.rx_agent.rx_ctrl.n_replay_entries;
  endfunction

  virtual function void check_results();
    expect_count("TL Flits received by B", env.sb_ab.n_matched, env.src_a.n_sent);
    expect_count("TL Flits received by A", env.sb_ba.n_matched, env.src_b.n_sent);
  endfunction
endclass: ualink_dl_replay_base_test

// A scripted partner sends the Acks and Replay Requests to A.
class ualink_dl_request_base_test extends ualink_dl_partner_base_test;
  `uvm_component_utils(ualink_dl_request_base_test)

  function new(string name = "ualink_dl_request_base_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  // New session with n payload flits outstanding at A, numbers 1 to n
  virtual task restart(int unsigned n);
    if (partner != null) finish();
    start_partner();
    send_payload(n);
    expect_count("outstanding", outstanding(), n);
  endtask

  virtual function void request(int first);
    partner.send(partner.command(3'b011, 0, first, 511));
  endfunction

  virtual function void ack(int number);
    partner.send(partner.command(3'b010, 0, number, 511));
  endfunction

  virtual function int unsigned n_replays();
    return env.dl_a.tx_agent.tx_ctrl.n_replays;
  endfunction

  // The payload flits that A sent since position first, as numbers. In Command Flits only
  // the three low bits are visible.
  virtual function void expect_numbers(string what, int unsigned first, int numbers[$]);
    int unsigned k = 0;
    for (int unsigned i = first; i < env.rec_a.flits.size(); i++) begin
      ualink_dl_flit f  = env.rec_a.flits[i];
      bit [23:0]     fh = {f.raw[626], f.raw[625], f.raw[624]};
      if (!fh[20]) continue;
      if (k == numbers.size()) begin
        `uvm_error("DL_COUNT", $sformatf("%s: more than %0d payload flits", what, k))
        return;
      end
      if (fh[22] ? (fh[10:8] != 3'(numbers[k])) : (fh[16:8] != 9'(numbers[k]))) begin
        `uvm_error("DL_COUNT", $sformatf("%s: payload flit %0d is not number %0d. %s", what, k, numbers[k], f.convert2string()))
        return;
      end
      if (k == 0 && fh[23:21] != 3'b001) `uvm_error("DL_COUNT", {what, ": the replay does not start with op 001"})
      k++;
    end
    expect_count({what, ", payload flits"}, k, numbers.size());
  endfunction

  // Ends the session. The partner asks for flits that B has already, so B is in its replay
  // state and what it received does not count.
  virtual task finish();
    partner.stop();
    env.reinit();
    env.sb_ab.clear_expected();
  endtask
endclass: ualink_dl_request_base_test

// ----------------------------------------------------------------------------
// Flit by flit against the reference model (own Python model, written from the text of
// the specification): the header of every flit of both ends. 4 flit times each way.
//   ONE_*    payload flit 9 has a CRC error
//   LIMIT_*  also the first replayed flit, Rx_replay_limit 18. After the limit every
//            good Command Flit sets the request count to 3 again (Q1).
// ----------------------------------------------------------------------------
class ualink_dl_replay_golden_test extends ualink_dl_replay_base_test;
  `uvm_component_utils(ualink_dl_replay_golden_test)

  localparam bit [23:0] ONE_A[48] = '{
    24'h5FF900, 24'h5FFA00, 24'h5FFB00, 24'h5FFC00, 24'h5FFD00, 24'h5FFE00, 24'h100700, 24'h5FF800,
    24'h5FF900, 24'h5FFA00, 24'h5FFB00, 24'h5FFC00, 24'h5FFD00, 24'h100E00, 24'h5FFF00, 24'h5FF800,
    24'h5FF900, 24'h5FFA00, 24'h300900, 24'h5FFA00, 24'h5FFB00, 24'h5FFC00, 24'h5FFD00, 24'h5FFE00,
    24'h5FFF00, 24'h301000, 24'h5FF900, 24'h5FFA00, 24'h5FFB00, 24'h5FFC00, 24'h5FFD00, 24'h5FFE00,
    24'h101700, 24'h5FF800, 24'h5FF900, 24'h5FFA00, 24'h5FFB00, 24'h5FFC00, 24'h5FFD00, 24'h101E00,
    24'h5FFF00, 24'h5FF800, 24'h5FF900, 24'h5FFA00, 24'h5FFB00, 24'h5FFC00, 24'h102500, 24'h5FFE00};
  localparam bit [23:0] ONE_B[48] = '{
    24'h4FFF00, 24'h4FFF00, 24'h4FFF00, 24'h4FFF00, 24'h400F00, 24'h401700, 24'h01FF00, 24'h402700,
    24'h402F00, 24'h403700, 24'h403F00, 24'h404700, 24'h404700, 24'h01FF00, 24'h604F00, 24'h404700,
    24'h604F00, 24'h404700, 24'h404700, 24'h404700, 24'h01FF00, 24'h604F00, 24'h404F00, 24'h405700,
    24'h405F00, 24'h406700, 24'h406F00, 24'h01FF00, 24'h407F00, 24'h408700, 24'h408F00, 24'h409700,
    24'h409F00, 24'h40A700, 24'h01FF00, 24'h40B700, 24'h40BF00, 24'h40C700, 24'h40CF00, 24'h40D700,
    24'h40DF00, 24'h01FF00, 24'h40EF00, 24'h40F700, 24'h40FF00, 24'h410700, 24'h410F00, 24'h411700};
  localparam bit [23:0] LIMIT_A[80] = '{
    24'h5FF900, 24'h5FFA00, 24'h5FFB00, 24'h5FFC00, 24'h5FFD00, 24'h5FFE00, 24'h100700, 24'h5FF800,
    24'h5FF900, 24'h5FFA00, 24'h5FFB00, 24'h5FFC00, 24'h5FFD00, 24'h100E00, 24'h5FFF00, 24'h5FF800,
    24'h5FF900, 24'h5FFA00, 24'h300900, 24'h5FFA00, 24'h5FFB00, 24'h5FFC00, 24'h5FFD00, 24'h5FFE00,
    24'h5FFF00, 24'h301000, 24'h5FF900, 24'h5FFA00, 24'h5FFB00, 24'h5FFC00, 24'h5FFD00, 24'h5FFE00,
    24'h101700, 24'h5FF800, 24'h5FF900, 24'h5FFA00, 24'h5FFB00, 24'h300900, 24'h5FFA00, 24'h5FFB00,
    24'h5FFC00, 24'h5FFD00, 24'h5FFE00, 24'h5FFF00, 24'h301000, 24'h5FF900, 24'h5FFA00, 24'h5FFB00,
    24'h5FFC00, 24'h5FFD00, 24'h5FFE00, 24'h301700, 24'h5FF800, 24'h5FF900, 24'h5FFA00, 24'h5FFB00,
    24'h5FFC00, 24'h5FFD00, 24'h101E00, 24'h5FFF00, 24'h5FF800, 24'h5FF900, 24'h5FFA00, 24'h5FFB00,
    24'h5FFC00, 24'h102500, 24'h5FFE00, 24'h5FFF00, 24'h5FF800, 24'h5FF900, 24'h5FFA00, 24'h5FFB00,
    24'h102C00, 24'h5FFD00, 24'h5FFE00, 24'h5FFF00, 24'h5FF800, 24'h5FF900, 24'h5FFA00, 24'h103300};
  localparam bit [23:0] LIMIT_B[80] = '{
    24'h4FFF00, 24'h4FFF00, 24'h4FFF00, 24'h4FFF00, 24'h400F00, 24'h401700, 24'h01FF00, 24'h402700,
    24'h402F00, 24'h403700, 24'h403F00, 24'h404700, 24'h404700, 24'h01FF00, 24'h604F00, 24'h404700,
    24'h604F00, 24'h404700, 24'h404700, 24'h404700, 24'h01FF00, 24'h604F00, 24'h404700, 24'h404700,
    24'h404700, 24'h404700, 24'h404700, 24'h01FF00, 24'h404700, 24'h404700, 24'h404700, 24'h404700,
    24'h404700, 24'h604F00, 24'h01FF00, 24'h404700, 24'h604F00, 24'h404700, 24'h404700, 24'h404700,
    24'h604F00, 24'h01FF00, 24'h405700, 24'h405F00, 24'h604F00, 24'h406F00, 24'h407700, 24'h407F00,
    24'h01FF00, 24'h604F00, 24'h409700, 24'h409F00, 24'h40A700, 24'h40AF00, 24'h40B700, 24'h01FF00,
    24'h40C700, 24'h40CF00, 24'h40D700, 24'h40DF00, 24'h40E700, 24'h40EF00, 24'h01FF00, 24'h40FF00,
    24'h410700, 24'h410F00, 24'h411700, 24'h411F00, 24'h412700, 24'h01FF00, 24'h413700, 24'h413F00,
    24'h414700, 24'h414F00, 24'h415700, 24'h415F00, 24'h01FF00, 24'h416F00, 24'h417700, 24'h417F00};

  function new(string name = "ualink_dl_replay_golden_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void configure_test();
    super.configure_test();
    cfg.replay_depth = 255;
  endfunction

  virtual task traffic();
    int unsigned a, b;
    set_delay(3);
    start_run(a, b);
    foreach (ONE_A[i]) begin
      check_header(env.rec_a.flits[a + i], ONE_A[i], $sformatf("one error, A, slot %0d", i));
      check_header(env.rec_b.flits[b + i], ONE_B[i], $sformatf("one error, B, slot %0d", i));
    end
    env.wait_idle();

    cfg.rx_replay_limit = 18;
    env.reinit();
    llr.cw_ab.corrupt_op      = 3'b001;
    llr.cw_ab.corrupt_op_next = 1;
    start_run(a, b);
    foreach (LIMIT_A[i]) begin
      check_header(env.rec_a.flits[a + i], LIMIT_A[i], $sformatf("limit, A, slot %0d", i));
      check_header(env.rec_b.flits[b + i], LIMIT_B[i], $sformatf("limit, B, slot %0d", i));
    end
  endtask

  // Slot 0 of the model: first slot of a group, six Command Flits until the next Explicit
  // Flit, and payload in every slot from now on. Slot 8 gets the CRC error.
  protected task start_run(output int unsigned a, output int unsigned b);
    ualink_dl_flit f;
    llr.cw_ab.corrupt_cw.delete();
    llr.wait_up();
    llr.wait_slots(20);
    do begin
      next_flit();
      f = env.rec_a.flits[env.rec_a.flits.size() - 1];
    end while (f.is_command() || llr.slot_a.slot % 4 != 0);
    f = env.rec_b.flits[env.rec_b.flits.size() - 1];
    if (f.is_command()) `uvm_error("DL_COUNT", "A and B are not in step")
    repeat (28) next_flit();                      // now in slot -1
    a = env.rec_a.flits.size();
    b = env.rec_b.flits.size();
    llr.cw_ab.corrupt_next(1, 9);
    burst(100);
    llr.wait_slots(100);
  endtask

  // Returns at the start of a flit time.
  protected task next_flit();
    int unsigned n = env.rec_a.flits.size();
    while (env.rec_a.flits.size() == n) #(cfg.tick_ps * 1ps / 2);
  endtask

  protected function void check_header(ualink_dl_flit f, bit [23:0] expected, string what);
    bit [23:0] fh = {f.raw[626], f.raw[625], f.raw[624]};
    if (fh != expected) `uvm_error("DL_GOLDEN", $sformatf("%s: header %06h, expected %06h", what, fh, expected))
  endfunction
endclass: ualink_dl_replay_golden_test

// ----------------------------------------------------------------------------
// One CRC error at a time: every position in a burst of 12 flits, the last flit
// included, with short and long delays. One replay each, never more.
// ----------------------------------------------------------------------------
class ualink_dl_replay_one_test extends ualink_dl_replay_base_test;
  `uvm_component_utils(ualink_dl_replay_one_test)

  function new(string name = "ualink_dl_replay_one_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    int unsigned delays[3] = '{0, 4, 15};
    int unsigned n = 0;
    llr.wait_up();
    foreach (delays[d]) begin
      set_delay(delays[d]);
      for (int unsigned k = 1; k <= 12; k++) begin
        burst(12);
        llr.cw_ab.corrupt_next(1, k);
        env.wait_idle();
        n++;
        expect_count($sformatf("delay %0d, flit %0d, Rx replay states", delays[d], k), n_entries(), n);
        expect_count($sformatf("delay %0d, flit %0d, replays", delays[d], k), n_replays(), n);
        llr.wait_slots($urandom_range(20, 15));
      end
    end
    expect_count("CRC errors", env.dl_b.rx_agent.rx_ctrl.n_bad_crc, n);
    expect_count("Replay Requests, three for each error", llr.cw_ba.n_requests, 3 * n);
  endtask
endclass: ualink_dl_replay_one_test

// ----------------------------------------------------------------------------
// Long replays: up to the whole buffer, across the wrap of the numbers
// ----------------------------------------------------------------------------
class ualink_dl_replay_many_test extends ualink_dl_replay_base_test;
  `uvm_component_utils(ualink_dl_replay_many_test)

  function new(string name = "ualink_dl_replay_many_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void configure_test();
    super.configure_test();
    cfg.replay_depth    = 255;
    cfg.rx_replay_limit = 200;                   // more than one round trip
  endfunction

  virtual task traffic();
    int unsigned n_start;
    set_delay(40);
    llr.wait_up();
    repeat (8) begin
      n_start = env.dl_a.tx_agent.tx_ctrl.n_replayed;
      burst(150);
      llr.cw_ab.corrupt_next(1, $urandom_range(20, 3));
      env.wait_idle();
      if (env.dl_a.tx_agent.tx_ctrl.n_replayed - n_start < 80)
        `uvm_error("DL_COUNT", $sformatf("only %0d flits replayed", env.dl_a.tx_agent.tx_ctrl.n_replayed - n_start))
    end
    expect_count("replays", n_replays(), 8);
  endtask
endclass: ualink_dl_replay_many_test

// ----------------------------------------------------------------------------
// Traffic in both directions, single errors in both directions, blocked slots. New TL
// Flits arrive during the replays. A NOP Flit with an error needs no replay.
// ----------------------------------------------------------------------------
class ualink_dl_replay_traffic_test extends ualink_dl_replay_base_test;
  `uvm_component_utils(ualink_dl_replay_traffic_test)

  function new(string name = "ualink_dl_replay_traffic_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    llr.cw_ab.delay_slots  = $urandom_range(8, 0);
    llr.cw_ba.delay_slots  = $urandom_range(8, 0);
    llr.slot_a.block_every = $urandom_range(40, 10);
    llr.slot_b.block_every = $urandom_range(40, 10);
    llr.wait_up();
    repeat (20) begin
      llr.cw_ab.corrupt_next(1, $urandom_range(30, 0));
      llr.cw_ba.corrupt_next(1, $urandom_range(30, 0));
      random_traffic(60, 2);
    end
    env.wait_idle();
    if (n_replays(0) == 0 || n_replays(1) == 0) `uvm_error("DL_COUNT", "no replay in one of the directions")
  endtask
endclass: ualink_dl_replay_traffic_test

// ----------------------------------------------------------------------------
// The three copies of a Replay Request, for groups of 1, 2 and 4 codewords. The link
// model checks that no group has two. A whole group may get lost, also the one with a
// copy: the replay still happens.
// ----------------------------------------------------------------------------
class ualink_dl_request_groups_test extends ualink_dl_replay_base_test;
  `uvm_component_utils(ualink_dl_request_groups_test)

  function new(string name = "ualink_dl_request_groups_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    int unsigned n_start, n;
    for (int unsigned size = 1; size <= 4; size *= 2) begin
      env.reinit();
      llr.set_interleave(size);
      llr.wait_up();
      for (int unsigned g = 0; g < 8; g++) begin
        n_start = llr.cw_ba.n_requests;
        n      = n_replays();
        burst(6);
        llr.cw_ab.corrupt_next(1, 2);
        llr.wait_slots(3);
        llr.cw_ba.lose_group[(llr.cw_ba.n_codewords + g) / size] = 1;
        env.wait_idle();
        llr.wait_slots(20);
        expect_count($sformatf("groups of %0d, Replay Requests", size), llr.cw_ba.n_requests - n_start, 3);
        if (n_replays() == n) `uvm_error("DL_COUNT", "no replay")
      end
      llr.cw_ba.lose_group.delete();
    end
  endtask
endclass: ualink_dl_request_groups_test

// ----------------------------------------------------------------------------
// The first two copies have a CRC error: the third one starts the replay.
// ----------------------------------------------------------------------------
class ualink_dl_request_lost_test extends ualink_dl_replay_base_test;
  `uvm_component_utils(ualink_dl_request_lost_test)

  function new(string name = "ualink_dl_request_lost_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    llr.wait_up();
    llr.cw_ba.corrupt_op = 3'b011;
    for (int unsigned k = 1; k <= 10; k++) begin
      llr.cw_ba.corrupt_op_next = 2;
      burst(8);
      llr.cw_ab.corrupt_next(1, $urandom_range(6, 1));
      env.wait_idle();
      expect_count("replays", n_replays(), k);
      expect_count("Replay Requests sent", llr.cw_ba.n_requests, 3 * k);
      llr.wait_slots($urandom_range(20, 15));
    end
  endtask
endclass: ualink_dl_request_lost_test

// ----------------------------------------------------------------------------
// Replay Requests that must not start a replay: numbers acknowledged before, never sent,
// 0, numbers that only the range formulas accept (Q6), and any number while nothing is
// outstanding. A valid one still works afterwards.
// ----------------------------------------------------------------------------
class ualink_dl_request_invalid_test extends ualink_dl_request_base_test;
  `uvm_component_utils(ualink_dl_request_invalid_test)

  ualink_dl_tb_catcher catcher;

  function new(string name = "ualink_dl_request_invalid_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    int          bad[8] = '{5, 4, 1, 511, 11, 261, 262, 300};
    int unsigned first;
    catcher             = ualink_dl_tb_catcher::type_id::create("catcher");
    catcher.expected_id = "DL_RX_HDR";
    uvm_report_cb::add(null, catcher);

    llr.wait_up();
    restart(10);
    send_ack(5);
    foreach (bad[i]) begin
      request(bad[i]);
      llr.wait_slots(3);
      expect_count($sformatf("requests ignored after %0d", bad[i]), env.dl_a.rx_agent.rx_ctrl.n_requests_ignored, i + 1);
    end
    request(0);
    llr.wait_slots(3);
    expect_count("errors reported for number 0", catcher.n_caught, 1);
    expect_count("replays", n_replays(), 0);

    first = env.rec_a.flits.size();
    request(6);
    llr.wait_slots(10);
    expect_numbers("request 6", first, '{6, 7, 8, 9, 10});
    expect_count("replays", n_replays(), 1);

    send_ack(10);
    llr.wait_slots(12);                            // the ignore window is over
    first = env.rec_a.flits.size();
    request(10);
    request(11);
    request(1);
    llr.wait_slots(10);
    expect_numbers("nothing outstanding", first, {});
    expect_count("replays", n_replays(), 1);
    finish();
  endtask
endclass: ualink_dl_request_invalid_test

// ----------------------------------------------------------------------------
// The ignore window: the 11 flits after a valid request are too early for another one,
// the 12th may restart the running replay. A flit with a CRC error counts as well.
// ----------------------------------------------------------------------------
class ualink_dl_request_window_test extends ualink_dl_request_base_test;
  `uvm_component_utils(ualink_dl_request_window_test)

  function new(string name = "ualink_dl_request_window_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    int            numbers[$];
    int unsigned   first;
    ualink_dl_flit f;
    llr.wait_up();
    restart(30);
    first = env.rec_a.flits.size();
    request(3);
    for (int i = 1; i <= 11; i++) begin
      f = partner.command(3'b011, 0, 5, 511);
      if (i == 4) f.raw[100] ^= 8'h01;
      partner.send(f);
    end
    request(7);
    llr.wait_slots(60);
    for (int i = 3; i <= 14; i++) numbers.push_back(i);
    for (int i = 7; i <= 30; i++) numbers.push_back(i);
    expect_numbers("restart", first, numbers);
    expect_count("requests ignored by the window", env.dl_a.rx_agent.rx_ctrl.n_requests_window, 10);
    expect_count("replays", n_replays(), 2);
    finish();
  endtask
endclass: ualink_dl_request_window_test

// ----------------------------------------------------------------------------
// Acks during a replay, and an Ack and a Replay Request in the same flit time. The
// expected flits are those of the reference model (run_same_step_cases.py).
// ----------------------------------------------------------------------------
class ualink_dl_ack_in_replay_test extends ualink_dl_request_base_test;
  `uvm_component_utils(ualink_dl_ack_in_replay_test)

  function new(string name = "ualink_dl_ack_in_replay_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    int unsigned first;
    llr.wait_up();

    // The Ack removes flits that were not replayed yet: they are skipped.
    restart(20);
    first = env.rec_a.flits.size();
    request(2);
    ack(1);
    ack(3);
    ack(3);
    ack(15);
    llr.wait_slots(20);
    expect_numbers("Ack 15 during the replay", first, '{2, 3, 4, 5, 16, 17, 18, 19, 20});
    expect_count("outstanding", outstanding(), 5);

    // The Ack covers everything: the replay ends, new payload goes on.
    restart(20);
    first = env.rec_a.flits.size();
    request(2);
    ack(1);
    ack(20);
    llr.wait_slots(20);
    expect_numbers("Ack 20 during the replay", first, '{2, 3});
    send_payload(2);
    expect_numbers("new payload", first, '{2, 3, 21, 22});

    // Payload that comes during the replay is sent after it.
    restart(20);
    first = env.rec_a.flits.size();
    request(16);
    llr.wait_slots(2);
    env.src_a.send_random();
    llr.wait_slots(20);
    expect_numbers("payload during the replay", first, '{16, 17, 18, 19, 20, 21});

    same_step("Request 3, Ack 4", 1, 4, '{5, 6}, 2);
    same_step("Ack 4, Request 3", 0, 4, {}, 2);
    same_step("Request 3, Ack 6", 1, 6, {}, 0);
    finish();
  endtask

  protected task same_step(string what, bit request_first, int number, int numbers[$], int unsigned left);
    int unsigned   first;
    ualink_dl_flit f_ack, f_req;
    restart(6);
    first = env.rec_a.flits.size();
    f_ack = partner.command(3'b010, 0, number, 511);
    f_req = partner.command(3'b011, 0, 3, 511);
    #(cfg.tick_ps * 2 * 1ps);
    llr.cw_ba.out_ap.write(request_first ? f_req : f_ack);
    llr.cw_ba.out_ap.write(request_first ? f_ack : f_req);
    llr.wait_slots(15);
    expect_numbers(what, first, numbers);
    expect_count({what, ", outstanding"}, outstanding(), left);
  endtask
endclass: ualink_dl_ack_in_replay_test

`endif // UALINK_DL_LLR_REPLAY_TESTS_SV
