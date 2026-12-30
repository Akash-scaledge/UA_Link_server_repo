`ifndef UALINK_DL_LLR_ACK_TESTS_SV
`define UALINK_DL_LLR_ACK_TESTS_SV

// ----------------------------------------------------------------------------
// Base of the tests in which a scripted partner answers A
// ----------------------------------------------------------------------------
class ualink_dl_partner_base_test extends ualink_dl_llr_base_test;
  `uvm_component_utils(ualink_dl_partner_base_test)

  ualink_dl_tb_partner partner;

  function new(string name = "ualink_dl_partner_base_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task start_partner();
    llr.wait_up();
    llr.watch_ab.enable = 0;
    llr.watch_ba.enable = 0;
    partner = ualink_dl_tb_partner::type_id::create("partner");
    partner.start(llr.cw_ba);
    llr.wait_slots(3);
  endtask

  // A sends n payload flits with one TL Flit each.
  virtual task send_payload(int unsigned n);
    repeat (n) begin
      env.src_a.send_random();
      llr.wait_slots(2);
    end
  endtask

  virtual function int unsigned outstanding();
    return env.dl_a.tx_agent.tx_ctrl.n_outstanding();
  endfunction

  // A NOP Flit with this Ack, processed when the task returns
  virtual task send_ack(int ack);
    partner.set_idle(511, ack);
    llr.wait_slots(3);
  endtask
endclass: ualink_dl_partner_base_test

// ----------------------------------------------------------------------------
// Every payload flit is acknowledged, with and without traffic in the other direction.
// ualink_dl_tb_ack_watch checks each single Ack.
// ----------------------------------------------------------------------------
class ualink_dl_ack_basic_test extends ualink_dl_llr_base_test;
  `uvm_component_utils(ualink_dl_ack_basic_test)

  function new(string name = "ualink_dl_ack_basic_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    llr.wait_up();
    repeat (10) begin                                    // Acks on NOP Flits only
      env.src_a.send_random();
      env.wait_idle();
      expect_count("outstanding at A", env.dl_a.tx_agent.tx_ctrl.n_outstanding(), 0);
    end
    expect_count("payload flits acknowledged", llr.watch_ab.n_acked_back, 10);
    llr.cw_ab.delay_slots = 5;
    llr.cw_ba.delay_slots = 3;
    random_traffic(100);                                 // Acks on payload flits as well
    env.wait_idle();
    expect_count("payload flits of A acknowledged", llr.watch_ab.n_acked_back, llr.watch_ab.n_sent);
    expect_count("payload flits of B acknowledged", llr.watch_ba.n_acked_back, llr.watch_ba.n_sent);
    if (llr.watch_ab.n_checked < 100) `uvm_error("DL_COUNT", "too few Acks were checked")
    expect_count("Acks ignored", env.dl_a.rx_agent.rx_ctrl.n_acks_ignored + env.dl_b.rx_agent.rx_ctrl.n_acks_ignored, 0);
  endtask
endclass: ualink_dl_ack_basic_test

// ----------------------------------------------------------------------------
// One Ack covers several flits: the oldest one, some, and all of them
// ----------------------------------------------------------------------------
class ualink_dl_ack_multiple_test extends ualink_dl_partner_base_test;
  `uvm_component_utils(ualink_dl_ack_multiple_test)

  function new(string name = "ualink_dl_ack_multiple_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    start_partner();
    send_payload(12);
    expect_count("outstanding before any Ack", outstanding(), 12);
    send_ack(1);
    expect_count("after Ack 1",  outstanding(), 11);
    send_ack(4);
    expect_count("after Ack 4",  outstanding(), 8);
    send_ack(12);
    expect_count("after Ack 12", outstanding(), 0);
    send_payload(2);
    send_ack(14);
    expect_count("after Ack 14", outstanding(), 0);
  endtask
endclass: ualink_dl_ack_multiple_test

// ----------------------------------------------------------------------------
// The same Ack again and again changes nothing and is no error
// ----------------------------------------------------------------------------
class ualink_dl_ack_duplicate_test extends ualink_dl_partner_base_test;
  `uvm_component_utils(ualink_dl_ack_duplicate_test)

  function new(string name = "ualink_dl_ack_duplicate_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    start_partner();
    send_payload(6);
    send_ack(2);
    llr.wait_slots(50);
    expect_count("outstanding after Ack 2, 50 times", outstanding(), 4);
    send_payload(2);
    expect_count("outstanding after two more flits", outstanding(), 6);
    send_ack(8);
    llr.wait_slots(50);
    expect_count("outstanding after Ack 8, 50 times", outstanding(), 0);
    expect_count("Acks ignored", env.dl_a.rx_agent.rx_ctrl.n_acks_ignored, 0);
  endtask
endclass: ualink_dl_ack_duplicate_test

// ----------------------------------------------------------------------------
// Acks that must not remove anything: too old, never sent, 0, and numbers that the
// range formulas accept although no such flit exists (Q6)
// ----------------------------------------------------------------------------
class ualink_dl_ack_invalid_test extends ualink_dl_partner_base_test;
  `uvm_component_utils(ualink_dl_ack_invalid_test)

  ualink_dl_tb_catcher catcher;

  function new(string name = "ualink_dl_ack_invalid_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    int unsigned ignored = 0;
    catcher             = ualink_dl_tb_catcher::type_id::create("catcher");
    catcher.expected_id = "DL_RX_HDR";
    uvm_report_cb::add(null, catcher);

    start_partner();
    send_payload(10);
    send_ack(5);
    expect_count("outstanding after Ack 5", outstanding(), 5);
    // Rx_last_ack = 5, Tx_last_seq = 10
    one_ack(4,   5, ignored);
    one_ack(1,   5, ignored);
    one_ack(511, 5, ignored);
    one_ack(11,  5, ignored);
    one_ack(261, 5, ignored);
    one_ack(262, 5, ignored);
    one_ack(300, 5, ignored);

    // number 0: the flit is dropped and reported
    partner.send(partner.command(3'b010, 0, 0, 511));
    llr.wait_slots(3);
    expect_count("errors reported for Ack 0", catcher.n_caught, 1);
    expect_count("outstanding after Ack 0", outstanding(), 5);

    // one flit outstanding: only 9 + 256 satisfies both formulas
    send_ack(9);
    one_ack(265, 1, ignored);
    // nothing outstanding: 10 + 255 and 10 + 256 satisfy both formulas
    send_ack(10);
    one_ack(265, 0, ignored);
    one_ack(266, 0, ignored);
    one_ack(267, 0, ignored);
    one_ack(9,   0, ignored);

    send_payload(3);
    send_ack(13);
    expect_count("outstanding at the end", outstanding(), 0);
  endtask

  protected task one_ack(int ack, int unsigned expected, inout int unsigned ignored);
    partner.send(partner.command(3'b010, 0, ack, 511));
    llr.wait_slots(3);
    ignored++;
    expect_count($sformatf("Acks ignored after Ack %0d", ack), env.dl_a.rx_agent.rx_ctrl.n_acks_ignored, ignored);
    expect_count($sformatf("outstanding after Ack %0d", ack), outstanding(), expected);
  endtask
endclass: ualink_dl_ack_invalid_test

// ----------------------------------------------------------------------------
// More than two rounds of sequence numbers, with Acks across the wrap
// ----------------------------------------------------------------------------
class ualink_dl_seq_wrap_test extends ualink_dl_llr_base_test;
  `uvm_component_utils(ualink_dl_seq_wrap_test)

  function new(string name = "ualink_dl_seq_wrap_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void configure_test();
    super.configure_test();
    cfg.replay_depth = $urandom_range(255, 30);
  endfunction

  virtual task traffic();
    llr.cw_ab.delay_slots = $urandom_range(14, 0);
    llr.cw_ba.delay_slots = $urandom_range(14, 0);
    llr.wait_up();
    while (llr.watch_ab.n_sent < 1100 || llr.watch_ba.n_sent < 1100) begin
      random_traffic(10, 2);
      if (env.dl_a.tx_agent.tl_in_fifo.used() > 500) env.wait_idle();
    end
  endtask

  virtual function void check_results();
    expect_count("payload flits of A acknowledged", llr.watch_ab.n_acked_back, llr.watch_ab.n_sent);
    expect_count("payload flits of B acknowledged", llr.watch_ba.n_acked_back, llr.watch_ba.n_sent);
    expect_count("TL Flits received by B", env.sb_ab.n_matched, env.src_a.n_sent);
    expect_count("TL Flits received by A", env.sb_ba.n_matched, env.src_b.n_sent);
  endfunction
endclass: ualink_dl_seq_wrap_test

// ----------------------------------------------------------------------------
// The receiver works out the 9-bit number from three bits. The partner sends more than
// 511 payload flits, mixed with NOP Flits, as Explicit and Command Flits.
// ----------------------------------------------------------------------------
class ualink_dl_seq_calc_test extends ualink_dl_partner_base_test;
  `uvm_component_utils(ualink_dl_seq_calc_test)

  function new(string name = "ualink_dl_seq_calc_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    int            seq = 511;
    ualink_dl_flit f;
    start_partner();
    repeat (1000) begin
      bit payload = ($urandom_range(9, 0) < 7);
      if (payload) seq = (seq == 511) ? 1 : seq + 1;
      if ($urandom_range(3, 0) == 0) f = partner.explicit_flit(payload, seq);
      else                           f = partner.command(3'b010, payload, 511, seq);
      if (payload) env.sb_ba.write_dl_tb_exp(partner.tl_of(f));
      partner.send(f);
      partner.set_idle(seq, 511);
      check_formula();
      llr.wait_slots(1);
    end
    llr.wait_slots(5);
    expect_count("last number accepted", env.dl_a.rx_agent.rx_ctrl.get_last_seq(), seq);
  endtask

  // All eight values of flitSeqLo against the definition: the first number after the
  // last one that has the same low bits; for a NOP the last one itself counts as well.
  protected function void check_formula();
    ualink_dl_rx_ctrl rx   = env.dl_a.rx_agent.rx_ctrl;
    int               last = rx.get_last_seq();
    int               want;
    for (int low = 0; low < 8; low++)
      for (int pl = 0; pl < 2; pl++) begin
        want = last + pl;
        while (want % 8 != low) want++;
        expect_count($sformatf("Rx_seq_calc, last %0d, low bits %0d, payload %0d", last, low, pl),
                     rx.calc_seq(partner.command(3'b010, pl, 511, low)), want % 512);
      end
  endfunction
endclass: ualink_dl_seq_calc_test

// ----------------------------------------------------------------------------
// flitSeqNo 0 in an Explicit Flit, and reserved op codes: dropped and reported, and the
// next correct flit is accepted
// ----------------------------------------------------------------------------
class ualink_dl_seq_invalid_test extends ualink_dl_partner_base_test;
  `uvm_component_utils(ualink_dl_seq_invalid_test)

  ualink_dl_tb_catcher catcher;

  function new(string name = "ualink_dl_seq_invalid_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    int unsigned n = 0;
    catcher             = ualink_dl_tb_catcher::type_id::create("catcher");
    catcher.expected_id = "DL_RX_HDR";
    uvm_report_cb::add(null, catcher);
    start_partner();
    for (int k = 1; k <= 3; k++) begin
      partner.send(partner.explicit_flit(1, 0));                      // number 0, payload
      partner.send(partner.explicit_flit(0, 0));                      // number 0, NOP
      partner.send(partner.explicit_flit(0, (k == 1) ? 511 : k - 1, 3'b001));   // NOP with op 001
      n += 3;
      for (int op = 4; op < 8; op++) begin
        partner.send(partner.command(3'(op), 1, 511, k));
        partner.send(partner.command(3'(op), 0, 511, k - 1));
        n += 2;
      end
      good_payload(k);
      partner.set_idle(k, 511);
      llr.wait_slots(16);
      expect_count("errors reported", catcher.n_caught, n);
      expect_count("payload flits accepted", env.dl_a.rx_agent.rx_ctrl.n_payload, k);
    end
    if (env.dl_a.is_halted()) `uvm_error("DL_COUNT", "the receiver stopped")
  endtask

  protected task good_payload(int seq);
    ualink_dl_flit f = partner.explicit_flit(1, seq);
    env.sb_ba.write_dl_tb_exp(partner.tl_of(f));
    partner.send(f);
  endtask
endclass: ualink_dl_seq_invalid_test

`endif // UALINK_DL_LLR_ACK_TESTS_SV
