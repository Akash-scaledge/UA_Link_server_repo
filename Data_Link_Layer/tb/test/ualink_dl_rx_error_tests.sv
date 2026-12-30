`ifndef UALINK_DL_RX_ERROR_TESTS_SV
`define UALINK_DL_RX_ERROR_TESTS_SV

// ----------------------------------------------------------------------------
// Base of the tests that make the receiver stop many times. One round:
//   1. the derived test tells the link of one direction what to disturb
//   2. run_round() sends 40 TL Flits both ways and checks that the receiver reports
//      exactly one error, delivers only what came before it, and that the other
//      direction is not affected
//   3. both ends are reinitialized
// The scoreboards check every delivered TL Flit.
// ----------------------------------------------------------------------------
virtual class ualink_dl_rx_error_base_test extends ualink_dl_base_test;

  localparam int TL_FLITS = 40;            // per round and direction: five DL Flits

  ualink_dl_tb_catcher  catcher;
  string                error_id;          // set by the derived test
  int unsigned          n_rounds;
  protected int unsigned m_n_a_to_b, m_n_b_to_a;   // TL Flits delivered so far

  function new(string name = "ualink_dl_rx_error_base_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    catcher             = ualink_dl_tb_catcher::type_id::create("catcher");
    catcher.expected_id = error_id;
    uvm_report_cb::add(null, catcher);
  endfunction

  function ualink_dl_tb_link link_of(bit b_to_a);
    return b_to_a ? env.link_ba : env.link_ab;
  endfunction

  // Change byte b of the n-th DL Flit of the next round.
  function void corrupt(bit b_to_a, int n, int b, bit [7:0] mask, bit fix_crc);
    ualink_dl_tb_link link = link_of(b_to_a);
    link.corrupt_nth     = link.n_flits + n;
    link.corrupt_byte    = b;
    link.corrupt_mask    = mask;
    link.corrupt_fix_crc = fix_crc;
  endfunction

  // n_good = DL Flits that arrive before the bad one
  // extra  = +1 when the link repeats a flit, -1 when it loses one
  task run_round(string what, bit b_to_a, int n_good, int extra = 0);
    ualink_dl_env           bad    = b_to_a ? env.dl_a  : env.dl_b;
    ualink_dl_env           other  = b_to_a ? env.dl_b  : env.dl_a;
    ualink_dl_tb_scoreboard bad_sb = b_to_a ? env.sb_ba : env.sb_ab;
    ualink_dl_tb_scoreboard ok_sb  = b_to_a ? env.sb_ab : env.sb_ba;
    ualink_dl_tb_link       link   = link_of(b_to_a);
    int unsigned caught  = catcher.n_caught;
    int unsigned good    = bad.rx_agent.gate.n_good;
    int unsigned dropped = bad.rx_agent.gate.n_dropped;
    int unsigned sent    = link.n_flits;
    int unsigned bad_n   = bad_sb.n_matched;
    int unsigned ok_n    = ok_sb.n_matched;

    `uvm_info("DL_TEST", $sformatf("round %0d, %s: %s", n_rounds, b_to_a ? "B to A" : "A to B", what), UVM_LOW)
    repeat (TL_FLITS) begin
      env.src_a.send_random();
      env.src_b.send_random();
    end
    env.wait_idle();

    expect_count({what, ": errors reported"},   catcher.n_caught - caught,       1);
    expect_count({what, ": good DL Flits"},     bad.rx_agent.gate.n_good - good, n_good);
    expect_count({what, ": dropped DL Flits"},  bad.rx_agent.gate.n_dropped - dropped,
                                                link.n_flits - sent + extra - n_good - 1);
    // the TL Flits that are complete in the good DL Flits
    expect_count({what, ": TL Flits delivered"}, bad_sb.n_matched - bad_n,
                                                 n_good * UALINK_DL_SECTORS / UALINK_DL_TL_SECTORS);
    expect_count({what, ": TL Flits delivered in the other direction"}, ok_sb.n_matched - ok_n, TL_FLITS);
    if (!bad.is_halted())  `uvm_error("DL_COUNT", {what, ": the receiver is not halted"})
    if (other.is_halted()) `uvm_error("DL_COUNT", {what, ": the other receiver is halted"})

    bad_sb.clear_expected();
    env.reinit();
    n_rounds++;
  endtask

  virtual task traffic();
    rounds();
    // normal traffic after the last error
    m_n_a_to_b = env.sb_ab.n_matched;
    m_n_b_to_a = env.sb_ba.n_matched;
    repeat (TL_FLITS) begin
      env.src_a.send_random();
      env.src_b.send_random();
    end
  endtask

  pure virtual task rounds();

  virtual function void check_results();
    expect_count("errors at the end",                    catcher.n_caught, n_rounds);
    expect_count("TL Flits delivered by B after reinit", env.sb_ab.n_matched - m_n_a_to_b, TL_FLITS);
    expect_count("TL Flits delivered by A after reinit", env.sb_ba.n_matched - m_n_b_to_a, TL_FLITS);
    if (env.dl_a.is_halted() || env.dl_b.is_halted())
      `uvm_error("DL_COUNT", "a receiver is still halted after reinit")
  endfunction

endclass: ualink_dl_rx_error_base_test

// ----------------------------------------------------------------------------
// CRC errors in every part of the DL Flit, in both directions, with one and with
// several wrong bits of a byte. Byte, bits and flit are random.
// ----------------------------------------------------------------------------
class ualink_dl_crc_random_test extends ualink_dl_rx_error_base_test;
  `uvm_component_utils(ualink_dl_crc_random_test)

  typedef enum { PAYLOAD, SEGMENT_HEADER, FLIT_HEADER, CRC_FIELD } region_e;

  protected region_e m_region;
  protected bit      m_b_to_a;
  protected bit      m_several_bits;

  covergroup cg_crc_error;
    cp_region:    coverpoint m_region;
    cp_direction: coverpoint m_b_to_a       { bins a_to_b  = {0};  bins b_to_a  = {1}; }
    cp_bits:      coverpoint m_several_bits { bins one_bit = {0};  bins several = {1}; }
    x_all:        cross cp_region, cp_direction, cp_bits;
  endgroup

  function new(string name = "ualink_dl_crc_random_test", uvm_component parent = null);
    super.new(name, parent);
    error_id     = "DL_RX_CRC";
    cg_crc_error = new();
  endfunction

  protected function int random_byte(region_e region);
    case (region)
      PAYLOAD:        return ualink_dl_flit::sector_offset($urandom_range(UALINK_DL_SECTORS - 1, 0), $urandom_range(3, 0));
      SEGMENT_HEADER: return ualink_dl_flit::seg_hdr_offset($urandom_range(UALINK_DL_SEGMENTS - 1, 0));
      FLIT_HEADER:    return UALINK_DL_HDR_OFFSET + $urandom_range(2, 0);
      default:        return UALINK_DL_CRC_OFFSET + $urandom_range(3, 0);
    endcase
  endfunction

  protected function bit [7:0] random_mask(bit several_bits);
    bit [7:0] mask = 8'h01 << $urandom_range(7, 0);
    while (several_bits && $countones(mask) < 2) mask = 8'($urandom_range(255, 1));
    return mask;
  endfunction

  virtual task rounds();
    region_e region = region.first();
    repeat (region.num()) begin
      for (int k = 0; k < 4; k++) begin
        int n = $urandom_range(4, 1);
        m_region       = region;
        m_b_to_a       = k[0];
        m_several_bits = k[1];
        corrupt(m_b_to_a, n, random_byte(region), random_mask(m_several_bits), 0);
        run_round({"CRC error, ", region.name()}, m_b_to_a, n - 1);
        cg_crc_error.sample();
      end
      region = region.next();
    end
  endtask
endclass: ualink_dl_crc_random_test

// ----------------------------------------------------------------------------
// Wrong sequence numbers with a valid CRC: wrong value, 0, lost and repeated flit
// ----------------------------------------------------------------------------
class ualink_dl_seq_error_test extends ualink_dl_rx_error_base_test;
  `uvm_component_utils(ualink_dl_seq_error_test)

  function new(string name = "ualink_dl_seq_error_test", uvm_component parent = null);
    super.new(name, parent);
    error_id = "DL_RX_SEQ";
  endfunction

  virtual task rounds();
    for (int d = 0; d < 2; d++) begin
      ualink_dl_tb_link link = link_of(d[0]);
      int n = $urandom_range(4, 1);

      // FH1 holds sequence number bits 7:0, bit 0 of FH2 is bit 8
      corrupt(d[0], n, UALINK_DL_HDR_OFFSET + 1, 8'($urandom_range(255, 1)), 1);
      run_round("wrong low bits", d[0], n - 1);
      corrupt(d[0], n, UALINK_DL_HDR_OFFSET + 2, 8'h01, 1);
      run_round("wrong bit 8", d[0], n - 1);
      corrupt(d[0], 1, UALINK_DL_HDR_OFFSET + 1, 8'h01, 1);
      run_round("sequence number 0", d[0], 0);

      link.drop_nth = link.n_flits + n;
      run_round("flit lost", d[0], n - 1, -1);
      link.repeat_nth = link.n_flits + n;
      run_round("flit repeated", d[0], n, 1);
    end
  endtask
endclass: ualink_dl_seq_error_test

// ----------------------------------------------------------------------------
// Flit headers that are not legal in Release 1, with a valid CRC: every op other
// than 0, and every reserved bit
// ----------------------------------------------------------------------------
class ualink_dl_hdr_error_test extends ualink_dl_rx_error_base_test;
  `uvm_component_utils(ualink_dl_hdr_error_test)

  function new(string name = "ualink_dl_hdr_error_test", uvm_component parent = null);
    super.new(name, parent);
    error_id = "DL_RX_HDR";
  endfunction

  virtual task rounds();
    ualink_dl_flit_hdr_t bad;
    for (int d = 0; d < 2; d++) begin
      for (int op = 1; op < 8; op++) begin
        bad    = '0;
        bad.op = 3'(op);
        one_header(d[0], bad, $sformatf("op %03b", op[2:0]));
      end
      for (int i = 0; i < 3; i++) begin
        bad                = '0;
        bad.reserved_hi[i] = 1'b1;
        one_header(d[0], bad, $sformatf("reserved bit %0d", 17 + i));
      end
      for (int i = 0; i < 8; i++) begin
        bad                = '0;
        bad.reserved_lo[i] = 1'b1;
        one_header(d[0], bad, $sformatf("reserved bit %0d", i));
      end
    end
  endtask

  // flip = header bits to invert; all of them are in one byte
  protected task one_header(bit b_to_a, ualink_dl_flit_hdr_t flip, string what);
    bit [23:0] bits = flip;
    int        n    = $urandom_range(4, 1);
    for (int b = 0; b < 3; b++)
      if (bits[8*b +: 8] != 0) corrupt(b_to_a, n, UALINK_DL_HDR_OFFSET + b, bits[8*b +: 8], 1);
    run_round({"illegal header, ", what}, b_to_a, n - 1);
  endtask
endclass: ualink_dl_hdr_error_test

// ----------------------------------------------------------------------------
// NOP Flits before, between and after the payload flits change nothing
// ----------------------------------------------------------------------------
class ualink_dl_nop_test extends ualink_dl_base_test;
  `uvm_component_utils(ualink_dl_nop_test)

  function new(string name = "ualink_dl_nop_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task traffic();
    env.link_ab.send_nop();
    env.link_ba.send_nop();
    env.link_ab.nop_max = 3;
    env.link_ba.nop_max = 3;
    repeat (20) begin
      repeat ($urandom_range(16, 1)) env.src_a.send_random();
      repeat ($urandom_range(16, 1)) env.src_b.send_random();
      #($urandom_range(20, 0) * cfg.tick_ps * 1ps);
    end
    env.wait_idle();
    env.link_ab.send_nop();
    env.link_ba.send_nop();
  endtask

  virtual function void check_results();
    expect_count("TL Flits received by B", env.sb_ab.n_matched,           env.src_a.n_sent);
    expect_count("TL Flits received by A", env.sb_ba.n_matched,           env.src_b.n_sent);
    expect_count("NOP Flits seen by B",    env.dl_b.rx_agent.gate.n_nop,  env.link_ab.n_nops);
    expect_count("NOP Flits seen by A",    env.dl_a.rx_agent.gate.n_nop,  env.link_ba.n_nops);
    expect_count("good DL Flits at B",     env.dl_b.rx_agent.gate.n_good, env.rec_a.flits.size());
    expect_count("good DL Flits at A",     env.dl_a.rx_agent.gate.n_good, env.rec_b.flits.size());
  endfunction
endclass: ualink_dl_nop_test

`endif // UALINK_DL_RX_ERROR_TESTS_SV
