`ifndef UALINK_DL_TX_CHECKER_SV
`define UALINK_DL_TX_CHECKER_SV

`uvm_analysis_imp_decl(_dl_chk_tl)
`uvm_analysis_imp_decl(_dl_chk_dl)

// ----------------------------------------------------------------------------
// Checks every transmitted DL Flit against the TL Flits given to the packer.
//
// The same TL Flits can be packed in several legal ways, because packing depends
// on when they arrive (spec 6.3.4). The checker takes only the "TL Flit present"
// bits from the actual flit, and works out every other byte itself.
//
// On purpose it shares no code with ualink_dl_packer or ualink_dl_flit: it has
// its own layout table and its own CRC. Do not replace them with common code.
// ----------------------------------------------------------------------------
class ualink_dl_tx_checker extends uvm_component;

  `uvm_component_utils(ualink_dl_tx_checker)

  uvm_analysis_imp_dl_chk_tl #(ualink_dl_tl_flit, ualink_dl_tx_checker) tl_imp;
  uvm_analysis_imp_dl_chk_dl #(ualink_dl_flit,    ualink_dl_tx_checker) dl_imp;

  // What each byte of the flit holds: 4*sector + byte, or one of the codes below
  localparam int CODE_SH  = 1000;    // + segment
  localparam int CODE_FH  = 1100;    // + byte
  localparam int CODE_CRC = 1200;   // + byte
  protected int m_map[640];

  protected ualink_dl_tl_flit m_tl_q[$];      // accepted, not yet seen in a DL Flit
  protected bit [7:0]         m_left[$];      // bytes of started TL Flits still to come
  protected int unsigned      m_seq = 1;
  protected bit               m_failed;       // compare nothing more after a mismatch

  bit                         llr_mode;       // Release 2 headers and NOP Flits, set by the environment
  protected int unsigned      m_since_explicit;

  int unsigned n_checked;

  function new(string name = "ualink_dl_tx_checker", uvm_component parent = null);
    super.new(name, parent);
    tl_imp = new("tl_imp", this);
    dl_imp = new("dl_imp", this);
    build_map();
  endfunction

  // --------------------------------------------------------------------------
  // Layout, written down row by row from Figure 6-4. The rows below are the only
  // places where a group of four bytes is not one whole sector.
  // --------------------------------------------------------------------------
  protected function void group4(int offset, int c0, int c1, int c2, int c3);
    m_map[offset]     = c0;
    m_map[offset + 1] = c1;
    m_map[offset + 2] = c2;
    m_map[offset + 3] = c3;
  endfunction

  protected function void build_map();
    int next = 0;
    foreach (m_map[i]) m_map[i] = -1;
    group4( 64, 4*31,      4*31 + 1,  4*31 + 2,  CODE_SH);
    group4(128, 4*47,      4*47 + 1,  4*47 + 2,  4*31 + 3);
    group4(192, 4*63,      4*63 + 1,  4*47 + 3,  CODE_SH + 1);
    group4(256, 4*79,      4*79 + 1,  4*63 + 2,  4*63 + 3);
    group4(320, 4*95,      4*79 + 2,  4*79 + 3,  CODE_SH + 2);
    group4(384, 4*111,     4*95 + 1,  4*95 + 2,  4*95 + 3);
    group4(448, 4*111 + 1, 4*111 + 2, 4*111 + 3, CODE_SH + 3);
    group4(576, 4*156,     4*156 + 1, 4*156 + 2, CODE_SH + 4);
    group4(624, CODE_FH,   CODE_FH + 1, CODE_FH + 2, 4*156 + 3);
    group4(636, CODE_CRC,  CODE_CRC + 1, CODE_CRC + 2, CODE_CRC + 3);
    for (int offset = 0; offset < 640; offset += 4) begin
      if (m_map[offset] != -1) continue;
      while (next inside {31, 47, 63, 79, 95, 111, 156}) next++;
      group4(offset, 4*next, 4*next + 1, 4*next + 2, 4*next + 3);
      next++;
    end
  endfunction

  // CRC-32 of IEEE 802.3, most significant term first. Bit i = coefficient of x^i.
  protected function bit [31:0] crc_802_3(const ref bit [7:0] bytes[640]);
    bit [31:0] rem = 32'hFFFF_FFFF;
    bit        feedback;
    foreach (bytes[i])
      for (int b = 0; b < 8; b++) begin
        feedback = rem[31] ^ bytes[i][b];
        rem      = {rem[30:0], 1'b0};
        if (feedback) rem = rem ^ 32'h04C1_1DB7;
      end
    return ~rem;
  endfunction

  virtual function void reset();
    m_tl_q.delete();
    m_left.delete();
    m_seq    = 1;
    m_failed = 0;
    m_since_explicit = 0;
  endfunction

  // Link down in Release 2 mode. TL Flits that waited for the first DL Up stay valid.
  virtual function void end_session(bit was_up);
    ualink_dl_tl_flit waiting[$] = m_tl_q;
    reset();
    if (!was_up) m_tl_q = waiting;
  endfunction

  virtual function bit is_idle();
    return m_failed || (m_tl_q.size() == 0 && m_left.size() == 0);
  endfunction

  virtual function void write_dl_chk_tl(ualink_dl_tl_flit t);
    m_tl_q.push_back(t);
  endfunction

  virtual function void write_dl_chk_dl(ualink_dl_flit t);
    bit [7:0]  payload[628];
    bit [7:0]  sh[5];
    bit [7:0]  expected[640];
    bit [31:0] crc;
    bit [23:0] fh;
    string     reason;
    bit        is_nop;

    if (m_failed) return;
    n_checked++;

    is_nop = llr_mode && !t.raw[626][4];
    if (is_nop) begin                             // all payload sectors and segment headers are 0
      foreach (payload[i]) payload[i] = 8'h00;
      foreach (sh[i])      sh[i]      = 8'h00;
    end
    else if (!expect_payload(t, payload, sh, reason)) begin
      fail(reason, t);
      return;
    end

    fh = 24'h10_0000 + (m_seq << 8);              // payload flit, op 000
    if (llr_mode && !expect_llr_header(t, is_nop, fh, reason)) begin
      fail(reason, t);
      return;
    end
    foreach (expected[i]) begin
      if      (m_map[i] >= CODE_CRC) expected[i] = 8'h00;
      else if (m_map[i] >= CODE_FH)  expected[i] = fh[8*(m_map[i] - CODE_FH) +: 8];
      else if (m_map[i] >= CODE_SH)  expected[i] = sh[m_map[i] - CODE_SH];
      else                           expected[i] = payload[m_map[i]];
    end
    crc = crc_802_3(expected);
    for (int b = 0; b < 4; b++) expected[636 + b] = crc[8*b +: 8];

    foreach (expected[i])
      if (t.raw[i] != expected[i]) begin
        fail($sformatf("byte %0d is %02h, expected %02h", i, t.raw[i], expected[i]), t);
        return;
      end

    if (!is_nop) m_seq = (m_seq == 511) ? 1 : m_seq + 1;
  endfunction

  // Release 2 headers (Tables 6-14 and 6-15). ackReqSeq depends on the receive side
  // and is taken from the flit; everything else is worked out here.
  protected function bit expect_llr_header(ualink_dl_flit t, bit is_nop, output bit [23:0] fh, output string reason);
    int unsigned seq = m_seq;
    bit [8:0]    ack = {t.raw[626][3:0], t.raw[625][7:3]};
    reason = "";
    if (is_nop) seq = (m_seq == 1) ? 511 : m_seq - 1;      // the last payload flit
    if (m_since_explicit == 6) begin                       // every seventh flit
      fh = {3'b000, !is_nop, 3'b000, seq[8:0], 8'h00};
      m_since_explicit = 0;
    end
    else begin
      fh = {3'b010, !is_nop, ack, seq[2:0], 8'h00};
      m_since_explicit++;
      if (ack == 0) begin
        reason = "Ack with the reserved sequence number 0";
        return 0;
      end
    end
    return 1;
  endfunction

  // Works out the 157 payload sectors and the segment headers.
  protected function bit expect_payload(ualink_dl_flit t, output bit [7:0] payload[628],
                                        output bit [7:0] sh[5], output string reason);
    int  pos = 0;                                 // next payload byte
    int  seg_end, half;
    bit  start0, start1;

    reason = "";
    foreach (payload[i]) payload[i] = 8'h00;
    foreach (sh[i])      sh[i]      = 8'h00;

    for (int seg = 0; seg < 5; seg++) begin
      half    = pos + 64;
      seg_end = pos + ((seg == 3) ? 124 : (seg == 4) ? 120 : 128);
      start0  = t.raw[67 + 128*seg][4];
      start1  = t.raw[67 + 128*seg][7];

      drain(payload, pos, seg_end);               // carry-over
      if (start0) begin
        if (!take(sh[seg], 0, seg, reason)) return 0;
        drain(payload, pos, seg_end);
      end
      else if (pos < half) pos = half;            // zero fill to the half segment

      if (start1) begin
        if (pos >= seg_end) begin
          reason = $sformatf("segment %0d starts TL Flit[1] but has no free sector", seg);
          return 0;
        end
        if (!take(sh[seg], 1, seg, reason)) return 0;
        drain(payload, pos, seg_end);
      end
      pos = seg_end;                              // zero fill to the end
    end
    return 1;
  endfunction

  protected function void drain(ref bit [7:0] payload[628], ref int pos, input int seg_end);
    while (pos < seg_end && m_left.size() > 0) begin
      payload[pos] = m_left.pop_front();
      pos++;
    end
  endfunction

  protected function bit take(ref bit [7:0] sh, input bit slot, input int seg, ref string reason);
    ualink_dl_tl_flit tl;
    if (m_tl_q.size() == 0) begin
      reason = $sformatf("segment %0d starts TL Flit[%0d] but no accepted TL Flit is waiting", seg, slot);
      return 0;
    end
    tl = m_tl_q.pop_front();
    if (slot) sh = sh | 8'h80 | (tl.msg << 5);
    else      sh = sh | 8'h10 | (tl.msg << 2);
    for (int i = 0; i < 64; i++) m_left.push_back(tl.data[8*i +: 8]);
    return 1;
  endfunction

  protected function void fail(string reason, ualink_dl_flit t);
    m_failed = 1;
    `uvm_error("DL_TX_CHK", $sformatf("%s; checking stops until reinit. %s\n%s",
                                      reason, t.convert2string(), t.hex_dump()))
  endfunction

endclass: ualink_dl_tx_checker

`endif // UALINK_DL_TX_CHECKER_SV
