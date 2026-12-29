`ifndef UALINK_DL_RX_CTRL_SV
`define UALINK_DL_RX_CTRL_SV

// ----------------------------------------------------------------------------
// Receive control in Release 2 mode (spec 6.6.6.2 to 6.6.6.4). It has no thread:
// ualink_dl_slot_engine calls process() for every received DL Flit.
//
// Milestone M2: CRC check, Ack processing, sequence number calculation, delivery of the
//   accepted flits in order.
//   Not yet: Replay Requests and the Rx replay state (M3). After a CRC error or an unexpected number nothing more is
//   delivered until the link goes down, as in Release 1.
// ----------------------------------------------------------------------------
class ualink_dl_rx_ctrl extends uvm_component;

  `uvm_component_utils(ualink_dl_rx_ctrl)

  uvm_analysis_port #(ualink_dl_flit) good_ap;     // accepted payload flits

  ualink_dl_tx_ctrl      tx_ctrl;                  // of the same endpoint
  ualink_dl_llr_coverage cov;                      // null when coverage is off

  // Registers of spec 6.6.4, written only here
  protected bit [8:0] rx_last_seq_calc = UALINK_DL_SEQ_DEFAULT;
  protected bit [8:0] rx_last_ack      = UALINK_DL_SEQ_DEFAULT;

  protected bit       m_stopped;                   // until M3, see above

  // statistics
  int unsigned n_payload, n_nop, n_bad_crc, n_bad_seq, n_bad_hdr, n_dropped;
  int unsigned n_acks, n_requests;                 // received
  int unsigned n_acks_ignored;                     // number out of range

  function new(string name = "ualink_dl_rx_ctrl", uvm_component parent = null);
    super.new(name, parent);
    good_ap = new("good_ap", this);
  endfunction

  virtual function void clear_state();
    rx_last_seq_calc = UALINK_DL_SEQ_DEFAULT;
    rx_last_ack      = UALINK_DL_SEQ_DEFAULT;
    m_stopped        = 0;
  endfunction

  // Number of the last flit accepted in order. The transmitter sends it as Ack.
  virtual function bit [8:0] get_last_seq();
    return rx_last_seq_calc;
  endfunction

  virtual function bit [8:0] get_last_ack();
    return rx_last_ack;
  endfunction

  virtual function bit is_stopped();
    return m_stopped;
  endfunction

  // Rx_seq_calc (6.6.4.1)
  virtual function bit [8:0] calc_seq(ualink_dl_flit flit);
    ualink_dl_flit_hdr_t hdr = flit.get_hdr();
    ualink_dl_cmd_hdr_t  cmd = flit.get_cmd_hdr();
    bit [2:0]            low;
    bit [3:0]            delta;
    if (!flit.is_command()) return hdr.seq_no;
    low   = cmd.seq_lo - rx_last_seq_calc[2:0];     // modulo 8
    delta = (low == 0 && cmd.payload) ? 4'd8 : {1'b0, low};
    return rx_last_seq_calc + delta;                // modulo 512
  endfunction

  virtual function void process(ualink_dl_flit flit);
    ualink_dl_flit_hdr_t hdr = flit.get_hdr();
    ualink_dl_cmd_hdr_t  cmd = flit.get_cmd_hdr();
    bit [8:0]            seq, expected;

    if (flit.get_crc() != flit.calc_crc()) begin
      n_bad_crc++;
      stop("DL_RX_CRC", "CRC error", flit);
      return;
    end
    if (!check_header(flit)) return;

    if (hdr.op == UALINK_DL_OP_ACK)     process_ack(cmd.ack_req_seq);
    if (hdr.op == UALINK_DL_OP_REQUEST) n_requests++;
    if (m_stopped) begin
      n_dropped++;
      return;
    end

    seq      = calc_seq(flit);
    expected = hdr.payload ? ualink_dl_next_seq(rx_last_seq_calc) : rx_last_seq_calc;
    if (seq != expected) begin
      n_bad_seq++;
      stop("DL_RX_SEQ", $sformatf("sequence number is %0d, expected %0d", seq, expected), flit);
      return;
    end
    rx_last_seq_calc = seq;
    if (hdr.payload) begin
      n_payload++;
      good_ap.write(flit);
    end
    else n_nop++;
  endfunction

  // Ack rules (6.6.6.3). An Ack that repeats the last one is valid and removes nothing.
  protected virtual function void process_ack(bit [8:0] ack);
    int unsigned n        = ualink_dl_seq_distance(rx_last_ack, ack);
    bit          in_range = (n <= UALINK_DL_SEQ_WINDOW) &&
                            (ualink_dl_seq_distance(ack, tx_ctrl.get_last_seq()) <= UALINK_DL_SEQ_WINDOW);
    n_acks++;
    // With 0 or 1 flits outstanding the range also holds numbers that were never sent.
    // They are ignored as well (assumption Q6).
    if (!in_range || n > tx_ctrl.n_outstanding()) begin
      n_acks_ignored++;
      if (cov != null) cov.sample_ack_ignored(in_range);
      `uvm_warning("DL_RX_ACK", $sformatf("Ack %0d ignored: last Ack %0d, last flit sent %0d", ack, rx_last_ack,
                                          tx_ctrl.get_last_seq()))
      return;
    end
    if (cov != null) cov.sample_ack(n);
    rx_last_ack = ack;
    tx_ctrl.acknowledge(n);
  endfunction

  // Flits that are dropped before the sequence check: op codes that are reserved
  // (assumption Q10) and the reserved sequence number 0 (6.6.6.3, 6.6.6.4).
  protected virtual function bit check_header(ualink_dl_flit flit);
    ualink_dl_flit_hdr_t hdr    = flit.get_hdr();
    ualink_dl_cmd_hdr_t  cmd    = flit.get_cmd_hdr();
    string               reason = "";
    if (hdr.op[2] || (hdr.op == UALINK_DL_OP_REPLAY && !hdr.payload)) reason = "reserved op code";
    else if (flit.is_command() && cmd.ack_req_seq == 0)               reason = "ackReqSeq is 0";
    else if (!flit.is_command() && hdr.seq_no == 0)                   reason = "flitSeqNo is 0";
    if (reason != "") begin
      n_bad_hdr++;
      `uvm_error("DL_RX_HDR", $sformatf("%s, flit dropped. %s", reason, flit.convert2string()))
      return 0;
    end
    // Reserved bits are ignored (assumption Q11).
    if (hdr.reserved_lo != 0 || (!flit.is_command() && hdr.reserved_hi != 0))
      `uvm_warning("DL_RX_HDR", {"reserved header bits are not 0. ", flit.convert2string()})
    return 1;
  endfunction

  protected function void stop(string id, string reason, ualink_dl_flit flit);
    if (m_stopped) return;
    m_stopped = 1;
    `uvm_error(id, $sformatf("%s; no replay in this version, nothing more is delivered until link down. %s",
                             reason, flit.convert2string()))
  endfunction

endclass: ualink_dl_rx_ctrl

`endif // UALINK_DL_RX_CTRL_SV
