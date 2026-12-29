`ifndef UALINK_DL_TX_CTRL_SV
`define UALINK_DL_TX_CTRL_SV

// ----------------------------------------------------------------------------
// Transmit control in Release 2 mode. It has no thread: ualink_dl_slot_engine calls
// send() once per flit time, and send() makes two separate choices:
//   1. the source of the flit   (spec 6.6.6.6): replayed payload, new payload, or a NOP
//   2. the header it carries    (spec 6.6.6.7): Explicit, Replay Request, or Ack
// Then it adds the CRC and publishes a copy; the replay buffer keeps the payload.
//
// Readings of the specification used here:
//   Q3  Tx_explicit_count is reloaded with 7 (text), not 0x1F (Figure 6-21).
//   Q4  Tx_ack_counter counts down from Tx_ack_time_out.
//   Q8  Every Explicit Flit with replayed payload has op 001.
//   Q16 Nothing clears Tx_replay_req_count when the receiver recovers.
// ----------------------------------------------------------------------------
class ualink_dl_tx_ctrl extends uvm_component;

  `uvm_component_utils(ualink_dl_tx_ctrl)

  uvm_analysis_port #(ualink_dl_flit) dl_ap;

  ualink_dl_config        cfg;
  ualink_dl_replay_buffer buffer;
  ualink_dl_llr_coverage  cov;                     // null when coverage is off

  // Registers of spec 6.6.5, written only here
  protected bit [8:0]  tx_last_seq       = UALINK_DL_SEQ_DEFAULT;
  protected int        tx_explicit_count = UALINK_DL_EXPLICIT_INTERVAL;
  protected bit        tx_replay;
  protected bit        tx_first_replay;
  protected bit [8:0]  tx_replay_req_seq_no;
  protected bit [1:0]  tx_replay_req_count;
  protected bit [23:0] tx_ack_counter;

  protected bit          m_request_sent;           // in this session, in m_request_group
  protected int unsigned m_request_group;

  // statistics
  int unsigned n_payload, n_replayed, n_nop, n_explicit, n_acks, n_requests;
  int unsigned n_replays;
  int unsigned n_full;                             // flit times without space for a payload

  function new(string name = "ualink_dl_tx_ctrl", uvm_component parent = null);
    super.new(name, parent);
    dl_ap = new("dl_ap", this);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    buffer     = ualink_dl_replay_buffer::type_id::create("buffer", this);
    buffer.cfg = cfg;
  endfunction

  virtual function void clear_state();
    tx_last_seq          = UALINK_DL_SEQ_DEFAULT;
    tx_explicit_count    = UALINK_DL_EXPLICIT_INTERVAL;
    tx_replay            = 0;
    tx_first_replay      = 0;
    tx_replay_req_seq_no = 0;
    tx_replay_req_count  = 0;
    m_request_sent       = 0;
    buffer.clear_state();
  endfunction

  // --------------------------------------------------------------------------
  // For the packing step of ualink_dl_slot_engine (spec 6.6.6.5)
  // --------------------------------------------------------------------------
  // Must return 1 before the packer may take a TL Flit.
  virtual function bit reserve();
    if (tx_replay) return 0;
    if (buffer.next_state() == ualink_dl_replay_buffer::NEXT_READY) return 0;   // waits for its slot
    if (buffer.reserve()) return 1;
    n_full++;
    return 0;
  endfunction

  // More TL data could go into a payload now
  virtual function bit has_space();
    return !tx_replay && buffer.has_space();
  endfunction

  // End of the packing. filled = 0: there was no TL data, the reservation is given back.
  virtual function void packing_done(bit filled, ualink_dl_flit flit, int unsigned n_tl);
    if (filled) buffer.set_ready(flit, n_tl);
    else        buffer.release_reservation();
  endfunction

  // --------------------------------------------------------------------------
  // For ualink_dl_rx_ctrl (spec 6.6.6.3)
  // --------------------------------------------------------------------------
  virtual function bit [8:0] get_last_seq();
    return tx_last_seq;
  endfunction

  virtual function int unsigned n_outstanding();
    return buffer.n_outstanding();
  endfunction

  // A valid Ack covers the n oldest payload flits.
  virtual function void acknowledge(int unsigned n);
    if (n == 0) return;
    buffer.retire(n);
    arm_ack_timer();
    if (tx_replay && buffer.n_to_replay() == 0) begin      // the Ack covers the rest (Q7)
      tx_replay       = 0;
      tx_first_replay = 0;
      if (cov != null) cov.sample_replay_cancelled();
    end
  endfunction

  // A valid Replay Request asks for all payload flits from the one after the n oldest.
  virtual function void start_replay(int unsigned n);
    if (cov != null) cov.sample_replay(buffer.n_outstanding() - n, buffer.n_outstanding(), tx_replay);
    buffer.start_replay(n);
    tx_replay       = 1;
    tx_first_replay = 1;
    n_replays++;
  endfunction

  // The receiver misses a flit: three Replay Requests (6.6.6.4)
  virtual function void request_replay();
    tx_replay_req_count = UALINK_DL_REQUEST_COPIES;
  endfunction

  virtual function int unsigned n_requests_pending();
    return tx_replay_req_count;
  endfunction

  virtual function bit is_replaying();
    return tx_replay;
  endfunction

  // At the entry to DL Up and with every Ack that removes a flit (6.6.6.8)
  virtual function void arm_ack_timer();
    tx_ack_counter = cfg.get_ack_time_out();
  endfunction

  // Once per flit time in DL Up. Returns 1 when no Ack came in time (6.6.6.8).
  virtual function bit tick();
    if (buffer.n_outstanding() == 0) return 0;
    if (tx_ack_counter > 0) tx_ack_counter--;
    return tx_ack_counter == 0;
  endfunction

  // All payload is sent and acknowledged. What is being packed belongs to the packer.
  virtual function bit is_idle();
    return buffer.n_outstanding() == 0 && buffer.next_state() != ualink_dl_replay_buffer::NEXT_READY;
  endfunction

  // Sends one flit. Payload is only allowed in DL Up. last_rx_seq is
  // Rx_last_seq_calc of the receive side. Returns 1 for a NOP Flit.
  virtual function bit send(bit payload_allowed, bit [8:0] last_rx_seq, int unsigned group);
    ualink_dl_flit         flit;
    ualink_dl_replay_entry entry;
    bit                    is_nop, is_replayed;
    bit [8:0]              seq_no;

    // 1. source
    if (tx_replay) begin
      entry       = buffer.next_replay();
      is_replayed = 1;
      seq_no      = entry.seq_no;
      if (buffer.n_to_replay() == 0) tx_replay = 0;
      if (!$cast(flit, entry.flit.clone())) `uvm_fatal("DL_TX", "clone failed")
      n_replayed++;
    end
    else if (payload_allowed && buffer.next_state() == ualink_dl_replay_buffer::NEXT_READY) begin
      tx_last_seq = ualink_dl_next_seq(tx_last_seq);   // the number is given here (6.6.6.1)
      seq_no      = tx_last_seq;
      entry       = buffer.commit(seq_no);
      if (!$cast(flit, entry.flit.clone())) `uvm_fatal("DL_TX", "clone failed")
      n_payload++;
    end
    else begin
      flit    = ualink_dl_flit::type_id::create("nop");   // all bytes are 0
      flit.id = n_nop;
      is_nop  = 1;
      seq_no  = tx_last_seq;
      n_nop++;
    end

    // 2. header
    choose_header(flit, seq_no, !is_nop, is_replayed, last_rx_seq, group);

    flit.set_crc(flit.calc_crc());
    `uvm_info("DL_TX", flit.convert2string(), UVM_HIGH)
    dl_ap.write(flit);
    return is_nop;
  endfunction

  protected virtual function void choose_header(ualink_dl_flit flit, bit [8:0] seq_no, bit payload, bit is_replayed,
                                                bit [8:0] last_rx_seq, int unsigned group);
    ualink_dl_flit_hdr_t hdr = '0;
    ualink_dl_cmd_hdr_t  cmd = '0;

    tx_explicit_count--;
    if (tx_first_replay || tx_explicit_count <= 0) begin
      tx_first_replay   = 0;
      tx_explicit_count = UALINK_DL_EXPLICIT_INTERVAL;
      hdr.op      = is_replayed ? UALINK_DL_OP_REPLAY : UALINK_DL_OP_ORIGINAL;
      hdr.payload = payload;
      hdr.seq_no  = seq_no;
      flit.set_hdr(hdr);
      n_explicit++;
    end
    else begin
      if (tx_replay_req_count > 0 && !(m_request_sent && m_request_group == group)) begin
        if (tx_replay_req_count == UALINK_DL_REQUEST_COPIES) tx_replay_req_seq_no = ualink_dl_next_seq(last_rx_seq);
        tx_replay_req_count--;
        m_request_sent  = 1;
        m_request_group = group;
        cmd.op          = UALINK_DL_OP_REQUEST;
        cmd.ack_req_seq = tx_replay_req_seq_no;
        n_requests++;
      end
      else begin
        cmd.op          = UALINK_DL_OP_ACK;
        cmd.ack_req_seq = last_rx_seq;
        n_acks++;
      end
      cmd.payload = payload;
      cmd.seq_lo  = seq_no[2:0];
      flit.set_cmd_hdr(cmd);
    end
    if (cov != null) cov.sample_tx(flit.get_hdr(), is_replayed, seq_no);
  endfunction

  // Rules of the implementation, checked once per flit time
  virtual function void check_rules(bit [8:0] rx_last_ack);
    int unsigned n = buffer.n_outstanding();
    if (cov != null) cov.sample_buffer(n, cfg.replay_depth);
    if (n > cfg.replay_depth)
      `uvm_error("DL_RULE", $sformatf("%0d outstanding flits, the replay buffer has %0d entries", n, cfg.replay_depth))
    if (n != ualink_dl_seq_distance(rx_last_ack, tx_last_seq))
      `uvm_error("DL_RULE", $sformatf("%0d outstanding flits, but Rx_last_ack is %0d and Tx_last_seq %0d",
                                      n, rx_last_ack, tx_last_seq))
    if (tx_replay != (buffer.n_to_replay() > 0))
      `uvm_error("DL_RULE", $sformatf("Tx_replay is %0b, but %0d flits wait for the replay", tx_replay, buffer.n_to_replay()))
    if (n > 0 && buffer.oldest_seq() != ualink_dl_next_seq(rx_last_ack))
      `uvm_error("DL_RULE", $sformatf("the oldest flit is %0d, but Rx_last_ack is %0d", buffer.oldest_seq(), rx_last_ack))
  endfunction

endclass: ualink_dl_tx_ctrl

`endif // UALINK_DL_TX_CTRL_SV
