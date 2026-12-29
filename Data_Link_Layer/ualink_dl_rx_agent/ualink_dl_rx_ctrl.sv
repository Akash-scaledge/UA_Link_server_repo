`ifndef UALINK_DL_RX_CTRL_SV
`define UALINK_DL_RX_CTRL_SV

// ----------------------------------------------------------------------------
// Receive control in Release 2 mode (spec 6.6.6.2 to 6.6.6.4, Figure 6-20). It has no
// thread: ualink_dl_slot_engine calls process() for every received DL Flit.
//
//   1. ignore window and CRC          6.6.6.2
//   2. Ack or Replay Request          6.6.6.3, always before the sequence check
//   3. sequence check and delivery    6.6.6.4
//
// The rules are implemented as written. Open points of the specification:
//   Q1   At Rx_replay_limit only Rx_bad_crc_count is cleared, not Rx_unexpected_count.
//        So every further good Command Flit sets Tx_replay_req_count to 3 again.
//   Q6   Numbers that pass the range check but are not in the Tx replay buffer are
//        ignored.
//   Q10  Reserved op codes: the flit is dropped and reported.
//   Q11  Reserved header bits are ignored.
// ----------------------------------------------------------------------------
class ualink_dl_rx_ctrl extends uvm_component;

  `uvm_component_utils(ualink_dl_rx_ctrl)

  uvm_analysis_port #(ualink_dl_flit) good_ap;     // accepted payload flits

  ualink_dl_config       cfg;
  ualink_dl_tx_ctrl      tx_ctrl;                  // of the same endpoint
  ualink_dl_llr_coverage cov;                      // null when coverage is off

  // Registers of spec 6.6.4, written only here
  protected bit [8:0] rx_last_seq_calc = UALINK_DL_SEQ_DEFAULT;
  protected bit [8:0] rx_last_ack      = UALINK_DL_SEQ_DEFAULT;
  protected bit [2:0] rx_bad_crc_count;
  protected bit [7:0] rx_unexpected_count;
  protected bit       rx_ambiguous;
  protected bit       rx_replay;
  protected bit [3:0] rx_replay_ignore_count;

  // statistics
  int unsigned n_payload, n_nop, n_dropped, n_bad_crc, n_bad_hdr;
  int unsigned n_replay_entries, n_limit;
  int unsigned n_acks,     n_acks_ignored;
  int unsigned n_requests, n_requests_window, n_requests_ignored;

  function new(string name = "ualink_dl_rx_ctrl", uvm_component parent = null);
    super.new(name, parent);
    good_ap = new("good_ap", this);
  endfunction

  virtual function void clear_state();
    rx_last_seq_calc       = UALINK_DL_SEQ_DEFAULT;
    rx_last_ack            = UALINK_DL_SEQ_DEFAULT;
    rx_bad_crc_count       = 0;
    rx_unexpected_count    = 0;
    rx_ambiguous           = 0;
    rx_replay              = 0;
    rx_replay_ignore_count = 0;
  endfunction

  // All registers have their default values
  virtual function bit is_default();
    return rx_last_seq_calc == UALINK_DL_SEQ_DEFAULT && rx_last_ack == UALINK_DL_SEQ_DEFAULT &&
           {rx_bad_crc_count, rx_unexpected_count, rx_ambiguous, rx_replay, rx_replay_ignore_count} == 0;
  endfunction

  // Number of the last flit accepted in order. The transmitter sends it as Ack.
  virtual function bit [8:0] get_last_seq();
    return rx_last_seq_calc;
  endfunction

  virtual function bit [8:0] get_last_ack();
    return rx_last_ack;
  endfunction

  virtual function bit is_in_replay();
    return rx_replay;
  endfunction

  virtual function bit is_ambiguous();
    return rx_ambiguous;
  endfunction

  virtual function int unsigned get_unexpected_count();
    return rx_unexpected_count;
  endfunction

  virtual function void process(ualink_dl_flit flit);
    ualink_dl_flit_hdr_t hdr = flit.get_hdr();
    ualink_dl_cmd_hdr_t  cmd = flit.get_cmd_hdr();

    if (rx_replay_ignore_count > 0) rx_replay_ignore_count--;
    if (flit.get_crc() != flit.calc_crc()) begin
      process_bad_crc(flit);
      return;
    end
    if (!check_header(flit)) return;
    if (hdr.op == UALINK_DL_OP_ACK)     process_ack(cmd.ack_req_seq);
    if (hdr.op == UALINK_DL_OP_REQUEST) process_request(cmd.ack_req_seq);
    process_sequence(flit);
  endfunction

  // --------------------------------------------------------------------------
  // Rx ingress rules (6.6.6.2)
  // --------------------------------------------------------------------------
  protected virtual function void process_bad_crc(ualink_dl_flit flit);
    n_bad_crc++;
    if (cov != null) cov.sample_rx(UALINK_DL_LLR_BAD_CRC, rx_replay, rx_ambiguous);
    if (rx_bad_crc_count < 7) rx_bad_crc_count++;
    if (rx_bad_crc_count >= UALINK_DL_AMBIGUOUS_LIMIT) rx_ambiguous = 1;
    if (rx_replay) count_unexpected();                 // the limit is not checked here
    `uvm_info("DL_RX", {"CRC error, flit discarded. ", flit.convert2string()}, UVM_MEDIUM)
  endfunction

  protected function void count_unexpected();
    if (rx_unexpected_count != 8'hFF) rx_unexpected_count++;
  endfunction

  // Flits that are dropped before the other rules: op codes that are reserved (Q10) and
  // the reserved sequence number 0 (6.6.6.3, 6.6.6.4).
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
    if (hdr.reserved_lo != 0 || (!flit.is_command() && hdr.reserved_hi != 0))
      `uvm_warning("DL_RX_HDR", {"reserved header bits are not 0. ", flit.convert2string()})
    return 1;
  endfunction

  // --------------------------------------------------------------------------
  // Rx Ack and Replay Request processing rules (6.6.6.3)
  // --------------------------------------------------------------------------
  // An Ack that repeats the last one is valid and removes nothing.
  protected virtual function void process_ack(bit [8:0] ack);
    int unsigned n        = ualink_dl_seq_distance(rx_last_ack, ack);
    bit          in_range = (n <= UALINK_DL_SEQ_WINDOW) &&
                            (ualink_dl_seq_distance(ack, tx_ctrl.get_last_seq()) <= UALINK_DL_SEQ_WINDOW);
    n_acks++;
    if (!in_range || n > tx_ctrl.n_outstanding()) begin      // Q6
      n_acks_ignored++;
      if (cov != null) cov.sample_ack_ignored(in_range);
      `uvm_info("DL_RX_ACK", $sformatf("Ack %0d ignored: last Ack %0d, last flit sent %0d", ack, rx_last_ack,
                                       tx_ctrl.get_last_seq()), UVM_LOW)
      return;
    end
    if (cov != null) cov.sample_ack(n);
    rx_last_ack = ack;
    tx_ctrl.acknowledge(n);
  endfunction

  protected virtual function void process_request(bit [8:0] first);
    int unsigned n        = ualink_dl_seq_distance(ualink_dl_next_seq(rx_last_ack), first);   // older flits
    bit          in_range = (n <= UALINK_DL_SEQ_WINDOW) &&
                            (ualink_dl_seq_distance(first, tx_ctrl.get_last_seq()) <= UALINK_DL_SEQ_WINDOW);
    n_requests++;
    if (rx_replay_ignore_count != 0) begin
      n_requests_window++;
      if (cov != null) cov.sample_request(2);
      return;
    end
    if (!in_range || n >= tx_ctrl.n_outstanding()) begin     // Q6
      n_requests_ignored++;
      if (cov != null) cov.sample_request(1);
      `uvm_info("DL_RX_REQ", $sformatf("Replay Request %0d ignored: last Ack %0d, last flit sent %0d", first, rx_last_ack,
                                       tx_ctrl.get_last_seq()), UVM_MEDIUM)
      return;
    end
    if (cov != null) cov.sample_request(0);
    rx_replay_ignore_count = UALINK_DL_IGNORE_WINDOW;
    tx_ctrl.start_replay(n);
  endfunction

  // --------------------------------------------------------------------------
  // Rx enqueuing rules (6.6.6.4)
  // --------------------------------------------------------------------------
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

  protected virtual function void process_sequence(ualink_dl_flit flit);
    bit                    payload = flit.is_payload();
    bit [8:0]              seq     = calc_seq(flit);
    ualink_dl_llr_result_e result;

    if (!flit.is_command() || (!rx_ambiguous && !rx_replay)) begin
      if (seq == (payload ? ualink_dl_next_seq(rx_last_seq_calc) : rx_last_seq_calc)) begin
        result = rx_replay ? UALINK_DL_LLR_RECOVER : UALINK_DL_LLR_ACCEPT;
        if (cov != null) cov.sample_rx(result, rx_replay, rx_ambiguous);
        rx_unexpected_count = 0;
        rx_last_seq_calc    = seq;
        rx_replay           = 0;
        rx_ambiguous        = 0;
        rx_bad_crc_count    = 0;
        if (payload) begin
          n_payload++;
          good_ap.write(flit);
        end
        else n_nop++;
        return;
      end
      if (!rx_replay) begin
        result = UALINK_DL_LLR_UNEXPECTED;
        n_replay_entries++;
        `uvm_info("DL_RX", $sformatf("number %0d after %0d, Replay Request scheduled. %s", seq, rx_last_seq_calc,
                                     flit.convert2string()), UVM_MEDIUM)
      end
      else result = UALINK_DL_LLR_DROP;
    end
    else if (rx_replay) result = (rx_unexpected_count + 1 >= cfg.rx_replay_limit) ? UALINK_DL_LLR_LIMIT : UALINK_DL_LLR_DROP;
    else                result = UALINK_DL_LLR_DROP;                 // ambiguous

    if (cov != null) cov.sample_rx(result, rx_replay, rx_ambiguous);
    n_dropped++;
    if (flit.is_command() && rx_replay) count_unexpected();
    case (result)
      UALINK_DL_LLR_UNEXPECTED: begin
        tx_ctrl.request_replay();
        rx_replay           = 1;
        rx_unexpected_count = 0;
      end
      UALINK_DL_LLR_LIMIT: begin
        tx_ctrl.request_replay();
        rx_bad_crc_count = 0;                      // as written, see Q1
        n_limit++;
      end
      default: ;
    endcase
  endfunction

endclass: ualink_dl_rx_ctrl

`endif // UALINK_DL_RX_CTRL_SV
