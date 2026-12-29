`ifndef UALINK_DL_LLR_NOP_TESTS_SV
`define UALINK_DL_LLR_NOP_TESTS_SV

// ----------------------------------------------------------------------------
// Exact bytes of the possible flits of milestone M1. The expected values come from a
// separate Python script, written from Figure 6-4 and Tables 6-14 and 6-15.
//
//   A: flits 1 to 11 are NOP (ten in DL NOP, one while the first payload is packed),
//      12 to 14 payload, then NOP. Every seventh flit is an Explicit Flit.
//   B: only NOP Flits. The Ack changes from 511 to 3.
// ----------------------------------------------------------------------------
class ualink_dl_header_golden_test extends ualink_dl_llr_base_test;
  `uvm_component_utils(ualink_dl_header_golden_test)

  function new(string name = "ualink_dl_header_golden_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    for (int k = 0; k < 29; k++) env.src_a.send(ramp(k));
    llr.wait_up();
    env.wait_idle();
    llr.wait_slots(10);
  endtask

  virtual function void check_results();
    int last;
    expect_count("TL Flits received by B", env.sb_ab.n_matched, 29);
    for (int n = 1; n <= 11; n++)
      if (n == 7) env.rec_a.expect_flit(n, 40'h0, 24'h00_ff_01, 32'h53_d4_78_64);
      else        env.rec_a.expect_flit(n, 40'h0, 24'h00_ff_4f, 32'h02_90_3d_ea);
    env.rec_a.expect_flit(12, 40'h90_90_90_90_90, 24'h00_f9_5f, 32'hac_09_74_a5);
    env.rec_a.expect_flit(13, 40'h90_90_90_90_90, 24'h00_fa_5f, 32'h2d_2e_bd_c9);
    env.rec_a.expect_flit(14, 40'h90_90_90_90_10, 24'h00_03_10, 32'h70_ce_06_3b);
    for (int n = 15; n <= 20; n++) env.rec_a.expect_flit(n, 40'h0, 24'h00_fb_4f, 32'h53_ae_9b_2c);
    env.rec_a.expect_flit(21, 40'h0, 24'h00_03_00, 32'h5a_50_3e_c5);

    // the last Ack Flit of B
    last = env.rec_b.flits.size();
    if (!env.rec_b.flits[last - 1].is_command()) last--;
    env.rec_b.expect_flit(last, 40'h0, 24'h00_1f_40, 32'h58_24_bd_9f);
  endfunction
endclass: ualink_dl_header_golden_test

// ----------------------------------------------------------------------------
// Every seventh flit is Explicit, over NOP, payload and blocked slots
// ----------------------------------------------------------------------------
class ualink_dl_explicit_interval_test extends ualink_dl_llr_base_test;
  `uvm_component_utils(ualink_dl_explicit_interval_test)

  function new(string name = "ualink_dl_explicit_interval_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    llr.slot_a.block_every = 9;
    random_traffic(60);
    llr.wait_slots(50);
  endtask

  virtual function void check_results();
    check_interval("A", env.rec_a);
    check_interval("B", env.rec_b);
  endfunction

  protected function void check_interval(string who, ualink_dl_tb_recorder rec);
    if (rec.flits.size() < 50) `uvm_error("DL_COUNT", {"too few flits from ", who})
    foreach (rec.flits[i])
      if (rec.flits[i].is_command() != ((i + 1) % 7 != 0))
        `uvm_error("DL_COUNT", $sformatf("flit %0d of %s: %s", i + 1, who, rec.flits[i].convert2string()))
  endfunction
endclass: ualink_dl_explicit_interval_test

// ----------------------------------------------------------------------------
// Without traffic there is one NOP Flit in every flit time. It repeats the number of
// the last payload flit and carries the last number received as Ack.
// ----------------------------------------------------------------------------
class ualink_dl_nop_idle_test extends ualink_dl_llr_base_test;
  `uvm_component_utils(ualink_dl_nop_idle_test)

  function new(string name = "ualink_dl_nop_idle_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    llr.wait_up();
    idle_period("before any payload", 511, 511);
    env.src_a.send_random();
    env.wait_idle();
    idle_period("after payload flit 1 of A", 1, 511);
    repeat (20) env.src_b.send_random();                 // 320 sectors: three DL Flits
    env.wait_idle();
    idle_period("after payload flits 1 to 3 of B", 1, 3);
  endtask

  virtual function void check_results();
    expect_count("TL Flits received by B", env.sb_ab.n_matched, 1);
    expect_count("TL Flits received by A", env.sb_ba.n_matched, 20);
  endfunction

  protected task idle_period(string what, bit [8:0] seq_a, bit [8:0] seq_b);
    int unsigned first_a, first_b;
    llr.wait_slots(3);
    first_a = env.rec_a.flits.size();
    first_b = env.rec_b.flits.size();
    llr.wait_slots(100);
    check_nops({what, ", A"}, env.rec_a, first_a, seq_a, seq_b);
    check_nops({what, ", B"}, env.rec_b, first_b, seq_b, seq_a);
  endtask

  protected function void check_nops(string what, ualink_dl_tb_recorder rec, int unsigned first,
                                     bit [8:0] seq, bit [8:0] ack);
    ualink_dl_flit       f;
    ualink_dl_flit_hdr_t hdr;
    ualink_dl_cmd_hdr_t  cmd;
    expect_count({what, ", flits in 100 flit times"}, rec.flits.size() - first, 100);
    for (int unsigned i = first; i < rec.flits.size(); i++) begin
      f   = rec.flits[i];
      hdr = f.get_hdr();
      cmd = f.get_cmd_hdr();
      if (hdr.payload || (f.is_command() ? (cmd.seq_lo != seq[2:0] || cmd.ack_req_seq != ack)
                                         : (hdr.seq_no != seq)))
        `uvm_error("DL_COUNT", $sformatf("%s: %s, expected a NOP with number %0d and Ack %0d", what,
                                         f.convert2string(), seq, ack))
    end
  endfunction
endclass: ualink_dl_nop_idle_test

// ----------------------------------------------------------------------------
// NOP and payload mixed, both directions: delays, group sizes, blocked slots, and more
// than 511 payload flits, so that the sequence number wraps
// ----------------------------------------------------------------------------
class ualink_dl_nop_mix_test extends ualink_dl_llr_base_test;
  `uvm_component_utils(ualink_dl_nop_mix_test)

  function new(string name = "ualink_dl_nop_mix_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    llr.cw_ab.delay_slots = $urandom_range(12, 0);
    llr.cw_ba.delay_slots = $urandom_range(12, 0);
    // half of the runs deliver exactly on a slot boundary of the receiver
    if ($urandom_range(1, 0)) llr.cw_ab.extra_delay_ps = llr.cw_ab.slot_ps/2;
    if ($urandom_range(1, 0)) llr.cw_ba.extra_delay_ps = llr.cw_ba.slot_ps/2;
    llr.set_interleave(1 << $urandom_range(2, 0));
    llr.slot_a.block_every = $urandom_range(20, 5);
    llr.slot_b.block_every = $urandom_range(20, 5);
    random_traffic(600);
    env.wait_idle();
    llr.wait_slots(30);
  endtask

  virtual function void check_results();
    int unsigned pay_a = check_direction("A to B", env.rec_a, env.dl_a, env.dl_b);
    int unsigned pay_b = check_direction("B to A", env.rec_b, env.dl_b, env.dl_a);
    if (pay_a <= 511 && pay_b <= 511) `uvm_error("DL_COUNT", "the sequence number did not wrap")
    check_last_ack("B", env.rec_b, pay_a);
    check_last_ack("A", env.rec_a, pay_b);
    expect_count("TL Flits received by B", env.sb_ab.n_matched, env.src_a.n_sent);
    expect_count("TL Flits received by A", env.sb_ba.n_matched, env.src_b.n_sent);
  endfunction

  protected function int unsigned check_direction(string what, ualink_dl_tb_recorder rec,
                                                  ualink_dl_env tx, ualink_dl_env rx);
    int unsigned n_nop;
    check_direction = 0;
    foreach (rec.flits[i]) if (rec.flits[i].is_payload()) check_direction++; else n_nop++;
    `uvm_info("DL_COUNT", $sformatf("%s: %0d payload and %0d NOP Flits", what, check_direction, n_nop), UVM_LOW)
    if (n_nop == 0) `uvm_error("DL_COUNT", {what, ": no NOP Flit was sent"})
    expect_count({what, ", payload flits accepted"}, rx.rx_agent.rx_ctrl.n_payload, check_direction);
    expect_count({what, ", TL Flits lost"}, tx.slot_engine.n_lost, 0);
  endfunction

  protected function void check_last_ack(string who, ualink_dl_tb_recorder rec, int unsigned n_payload);
    ualink_dl_cmd_hdr_t cmd;
    int                 last = rec.flits.size() - 1;
    if (!rec.flits[last].is_command()) last--;
    cmd = rec.flits[last].get_cmd_hdr();
    expect_count({"last Ack of ", who}, cmd.ack_req_seq, (n_payload - 1) % 511 + 1);
  endfunction
endclass: ualink_dl_nop_mix_test

`endif // UALINK_DL_LLR_NOP_TESTS_SV
