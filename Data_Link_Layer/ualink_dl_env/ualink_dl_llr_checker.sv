`ifndef UALINK_DL_LLR_CHECKER_SV
`define UALINK_DL_LLR_CHECKER_SV

`uvm_analysis_imp_decl(_dl_chk_rx)

// ----------------------------------------------------------------------------
// Checks every flit that an endpoint sends in Release 2 mode against what crossed its
// ports before: TL Flits accepted, DL Flits sent, and DL Flits received.
//
// Rules for changes in this file: it has no handle to the controllers, reads none of
// their registers, and uses no function, header type or constant of the DL package. It
// keeps whole payloads and counts them from 1 without a wrap; numbers are only turned
// into 1 to 511 when they are compared with a header. Do not replace this by common code.
//
// It inherits the packing check, the layout table and the CRC of the Release 1 checker,
// which are separate from the DL as well.
//
// Checks:   header bits and CRC, one Explicit Flit in seven
//           new payload:      content, numbers without a gap, never during a replay
//           replayed payload: same content and number, order, start at the requested
//                             flit, first one Explicit, only after a Replay Request
//           NOP:              repeats the last number, content 0, never during a replay
//           Ack:              names the last flit received in order
//           Replay Request:   names the first missing flit, has a reason, three copies
//           buffer:           never more unacknowledged flits than cfg.replay_depth
// The group rule for Replay Requests is checked by the link model, which knows the
// codewords.
// ----------------------------------------------------------------------------
class ualink_dl_llr_checker extends ualink_dl_tx_checker;

  `uvm_component_utils(ualink_dl_llr_checker)

  uvm_analysis_imp_dl_chk_rx #(ualink_dl_flit, ualink_dl_llr_checker) rx_imp;

  ualink_dl_config cfg;                    // only replay_depth is used

  // Flits that three copies of a Replay Request may take, with groups of four and an
  // Explicit Flit in between. Codewords that the RS uses are not visible here, they
  // only make it shorter.
  localparam int REQUEST_TIME = 14;

  typedef struct {
    bit [7:0] payload[628];
    bit [7:0] sh[5];
  } content_t;

  // Transmit side. Payload flits are counted 1, 2, 3, ...
  protected content_t    m_kept[$];        // sent, not acknowledged; m_kept[0] is flit m_acked + 1
  protected int unsigned m_sent;           // new payload flits
  protected int unsigned m_acked;          // covered by the Acks that arrived
  protected int unsigned m_replay_next;    // next flit of the replay, 0 = no replay
  protected bit          m_replay_start;   // it is the first one
  protected int unsigned m_since_start;    // flits received since the last valid request
  protected int unsigned m_since_explicit;

  // Receive side
  protected ualink_dl_flit m_rx[$];
  protected realtime       m_rx_time[$];
  protected int unsigned m_rcvd;           // payload flits received in order
  protected int unsigned m_rcvd_before;    // ... when the previous flit was sent
  protected bit          m_missing;        // flit m_rcvd + 1 is known to be missing
  protected int unsigned m_bad_in_a_row;   // CRC errors since the last flit in order

  // Replay Requests sent
  protected int unsigned m_burst;          // the flit that the present copies ask for
  protected int unsigned m_copies_left;    // copies that may follow after the flit arrived
  protected int unsigned m_wait_flits;     // flits sent since then, while copies are missing
  protected int unsigned m_wait_copies;

  // statistics
  int unsigned n_new, n_replayed, n_nop, n_acks, n_requests;

  function new(string name = "ualink_dl_llr_checker", uvm_component parent = null);
    super.new(name, parent);
    rx_imp = new("rx_imp", this);
  endfunction

  virtual function void reset();
    super.reset();
    clear_session();
    m_rx.delete();
    m_rx_time.delete();
  endfunction

  protected function void clear_session();
    m_kept.delete();
    m_sent           = 0;
    m_acked          = 0;
    m_replay_next    = 0;
    m_replay_start   = 0;
    m_since_start    = 1000;
    m_since_explicit = 0;
    m_rcvd           = 0;
    m_rcvd_before    = 0;
    m_missing        = 0;
    m_bad_in_a_row   = 0;
    m_burst          = 0;
    m_copies_left    = 0;
    m_wait_copies    = 0;
    m_failed         = 0;
  endfunction

  // The link enters DL NOP: what arrived before does not count.
  virtual function void start_session();
    clear_session();
    while (m_rx.size() > 0 && m_rx_time[0] < $realtime) begin
      void'(m_rx.pop_front());
      void'(m_rx_time.pop_front());
    end
  endfunction

  // Link down. TL Flits that waited for the first DL Up stay valid.
  virtual function void end_session(bit was_up);
    if (was_up) begin
      m_tl_q.delete();
      m_left.delete();
    end
    clear_session();
  endfunction

  virtual function bit is_idle();
    return super.is_idle() && (m_failed || m_kept.size() == 0);
  endfunction

  virtual function void write_dl_chk_rx(ualink_dl_flit t);
    m_rx.push_back(t);
    m_rx_time.push_back($realtime);
  endfunction

  // 1 -> 1, 511 -> 511, 512 -> 1. 0 (nothing sent) is 511 on the link.
  protected function int number_of(int unsigned count);
    return (count + 510) % 511 + 1;
  endfunction

  protected function void take_content(ualink_dl_flit t, output content_t c);
    foreach (m_map[i]) begin
      if      (m_map[i] >= CODE_FH) continue;
      else if (m_map[i] >= CODE_SH) c.sh[m_map[i] - CODE_SH]  = t.raw[i];
      else                          c.payload[m_map[i]]       = t.raw[i];
    end
  endfunction

  protected function bit crc_ok(ualink_dl_flit t);
    bit [7:0]  bytes[640];
    bit [31:0] crc;
    foreach (bytes[i]) bytes[i] = (i < 636) ? t.raw[i] : 8'h00;
    crc = crc_802_3(bytes);
    return crc == {t.raw[639], t.raw[638], t.raw[637], t.raw[636]};
  endfunction

  // --------------------------------------------------------------------------
  // Received flits, handled just before the next flit is sent
  // --------------------------------------------------------------------------
  protected function void look_at_received();
    while (m_rx.size() > 0 && m_rx_time[0] < $realtime) begin
      received(m_rx.pop_front());
      void'(m_rx_time.pop_front());
    end
  endfunction

  protected function void received(ualink_dl_flit t);
    bit [23:0]   fh      = {t.raw[626], t.raw[625], t.raw[624]};
    bit [2:0]    op      = fh[23:21];
    bit          payload = fh[20];
    int unsigned wanted;                      // count of the flit that is in order now
    bit          fits;

    m_since_start++;
    if (!crc_ok(t)) begin
      m_bad_in_a_row++;
      return;
    end
    if (op > 3 || (op == 1 && !payload)) return;         // reserved
    if (op < 2 && fh[16:8] == 0) return;
    if (op >= 2 && fh[19:11] == 0) return;

    if (op == 2) begin                                   // Ack
      for (int unsigned c = m_acked + 1; c <= m_sent; c++)
        if (number_of(c) == fh[19:11]) begin
          repeat (c - m_acked) void'(m_kept.pop_front());
          m_acked = c;
          if (m_replay_next != 0 && m_replay_next <= c) m_replay_next = (c == m_sent) ? 0 : c + 1;
          break;
        end
    end
    if (op == 3 && m_since_start >= 12) begin            // Replay Request
      for (int unsigned c = m_acked + 1; c <= m_sent; c++)
        if (number_of(c) == fh[19:11]) begin
          m_replay_next  = c;
          m_replay_start = 1;
          m_since_start  = 0;
          break;
        end
    end
    if (m_replay_next == 0) m_replay_start = 0;

    // Is it the next one in order? Three bits of the number are only trusted while no
    // flit is missing and fewer than seven CRC errors came in a row.
    wanted = payload ? m_rcvd + 1 : m_rcvd;
    if (op < 2) fits = (fh[16:8] == number_of(wanted));
    else begin
      if (m_missing || m_bad_in_a_row >= 7) return;
      fits = (fh[10:8] == number_of(wanted) % 8);
    end
    if (fits) begin
      if (payload) m_rcvd++;
      if (m_missing) m_copies_left = 3;
      m_missing      = 0;
      m_bad_in_a_row = 0;
      m_wait_copies  = 0;
    end
    else if (!m_missing) begin
      m_missing     = 1;
      m_wait_copies = 3;
      m_wait_flits  = 0;
    end
  endfunction

  // --------------------------------------------------------------------------
  // Sent flits
  // --------------------------------------------------------------------------
  virtual function void write_dl_chk_dl(ualink_dl_flit t);
    bit [23:0]   fh = {t.raw[626], t.raw[625], t.raw[624]};
    content_t    actual, expected;
    bit          payload = fh[20];
    bit          starts;
    int unsigned count;                                  // which payload flit it should be
    string       reason = "";

    if (m_failed) return;
    n_checked++;
    look_at_received();
    take_content(t, actual);

    // which flit has to come now, and with what content
    if (m_replay_next != 0) begin
      count  = m_replay_next;
      starts = m_replay_start;
      if (!payload) reason = $sformatf("NOP, but payload flit %0d has to be replayed", count);
      else expected = m_kept[count - m_acked - 1];
      n_replayed++;
    end
    else if (payload) begin
      count = m_sent + 1;
      if (expect_payload(t, expected.payload, expected.sh, reason)) begin
        m_kept.push_back(expected);
        m_sent++;
      end
      if (m_sent - m_acked > cfg.replay_depth) reason = $sformatf("%0d flits without an Ack, more than the buffer holds", m_sent - m_acked);
      n_new++;
    end
    else begin
      count = m_sent;
      foreach (expected.payload[i]) expected.payload[i] = 8'h00;
      foreach (expected.sh[i])      expected.sh[i]      = 8'h00;
      n_nop++;
    end
    if (reason == "") reason = compare(actual, expected);
    if (reason == "") reason = check_header(fh, count, starts, m_replay_next != 0);
    if (reason == "" && !crc_ok(t)) reason = "wrong CRC";
    if (reason != "") begin
      fail($sformatf("payload flit %0d: %s", count, reason), t);
      return;
    end

    if (m_replay_next != 0) m_replay_next = (count == m_sent) ? 0 : count + 1;
    m_replay_start = 0;
    m_rcvd_before  = m_rcvd;
  endfunction

  protected function string compare(content_t actual, content_t expected);
    foreach (expected.payload[i])
      if (actual.payload[i] != expected.payload[i])
        return $sformatf("payload byte %0d is %02h, expected %02h", i, actual.payload[i], expected.payload[i]);
    foreach (expected.sh[i])
      if (actual.sh[i] != expected.sh[i])
        return $sformatf("segment header %0d is %02h, expected %02h", i, actual.sh[i], expected.sh[i]);
    return "";
  endfunction

  protected function string check_header(bit [23:0] fh, int unsigned count, bit starts, bit replayed);
    int number = number_of(count);
    if (m_wait_copies > 0) m_wait_flits++;
    if (starts || m_since_explicit == 6) begin
      m_since_explicit = 0;
      if (fh != {replayed ? 3'b001 : 3'b000, fh[20], 3'b000, number[8:0], 8'h00})
        return $sformatf("header %06h, expected an Explicit Flit with number %0d%s", fh, number, replayed ? ", replay" : "");
      return check_copies();
    end
    m_since_explicit++;
    if (fh[10:0] != {number[2:0], 8'h00}) return $sformatf("header %06h, expected a Command Flit with number %0d", fh, number);
    case (fh[23:21])
      3'b010: begin
        n_acks++;
        if (fh[19:11] != number_of(m_rcvd) && fh[19:11] != number_of(m_rcvd_before))
          return $sformatf("Ack %0d, but the last flit received in order is %0d", fh[19:11], number_of(m_rcvd));
      end
      3'b011: begin
        n_requests++;
        if (check_request(fh[19:11]) != "") return check_request(fh[19:11]);
        count_request(fh[19:11]);
      end
      default: return $sformatf("op %03b in a Command Flit", fh[23:21]);
    endcase
    return check_copies();
  endfunction

  // A copy repeats the number of the burst. A new burst names the first missing flit and
  // needs a reason. After the flit arrived, copies that wait may still come (Q16).
  protected function string check_request(int number);
    if (m_missing) begin
      if (number != number_of(m_rcvd + 1))
        return $sformatf("Replay Request %0d, but the first missing flit is %0d", number, number_of(m_rcvd + 1));
      return "";
    end
    if (m_copies_left == 0) return $sformatf("Replay Request %0d without a reason", number);
    if (number != number_of(m_burst) && number != number_of(m_rcvd + 1) && number != number_of(m_rcvd_before + 1))
      return $sformatf("Replay Request %0d, neither the last one (%0d) nor the next flit (%0d)", number,
                       number_of(m_burst), number_of(m_rcvd + 1));
    return "";
  endfunction

  protected function void count_request(int number);
    m_burst  = (number == number_of(m_rcvd + 1)) ? m_rcvd + 1 : m_burst;
    if (!m_missing) m_copies_left--;
    if (m_wait_copies > 0) m_wait_copies--;
  endfunction

  protected function string check_copies();
    if (m_wait_copies > 0 && m_wait_flits > REQUEST_TIME)
      return $sformatf("%0d copies of the Replay Request are missing", m_wait_copies);
    return "";
  endfunction

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("DL_LLR_CHK", $sformatf("checked: %0d new, %0d replayed, %0d NOP Flits; %0d Acks, %0d Replay Requests",
                                      n_new, n_replayed, n_nop, n_acks, n_requests), UVM_LOW)
  endfunction

endclass: ualink_dl_llr_checker

`endif // UALINK_DL_LLR_CHECKER_SV
