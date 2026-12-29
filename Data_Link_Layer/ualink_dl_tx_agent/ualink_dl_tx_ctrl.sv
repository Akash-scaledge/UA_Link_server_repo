`ifndef UALINK_DL_TX_CTRL_SV
`define UALINK_DL_TX_CTRL_SV

// ----------------------------------------------------------------------------
// Transmit control in Release 2 mode. It has no thread: ualink_dl_slot_engine calls
// send() once per flit time, and send() makes two separate choices:
//   1. the source of the flit   (spec 6.6.6.6): payload that is ready, or a NOP
//   2. the header it carries    (spec 6.6.6.7): Explicit or Command
// Then it adds the CRC and publishes a copy; the replay buffer keeps the payload.
//
// Milestone M2: new payload and NOP; Explicit and Ack headers; Tx replay buffer.
//   Not yet: replayed payload and Replay Requests (M3), ack timeout (M4).
// ----------------------------------------------------------------------------
class ualink_dl_tx_ctrl extends uvm_component;

  `uvm_component_utils(ualink_dl_tx_ctrl)

  uvm_analysis_port #(ualink_dl_flit) dl_ap;

  ualink_dl_config        cfg;
  ualink_dl_replay_buffer buffer;
  ualink_dl_llr_coverage  cov;                     // null when coverage is off

  // Registers of spec 6.6.5, written only here
  protected bit [8:0] tx_last_seq       = UALINK_DL_SEQ_DEFAULT;
  protected int       tx_explicit_count = UALINK_DL_EXPLICIT_INTERVAL;

  // statistics
  int unsigned n_payload, n_nop, n_explicit, n_acks;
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
    tx_last_seq       = UALINK_DL_SEQ_DEFAULT;
    tx_explicit_count = UALINK_DL_EXPLICIT_INTERVAL;
    buffer.clear_state();
  endfunction

  // --------------------------------------------------------------------------
  // For the packing step of ualink_dl_slot_engine (spec 6.6.6.5)
  // --------------------------------------------------------------------------
  // Must return 1 before the packer may take a TL Flit.
  virtual function bit reserve();
    if (buffer.next_state() == ualink_dl_replay_buffer::NEXT_READY) return 0;   // slot was blocked
    if (buffer.reserve()) return 1;
    n_full++;
    return 0;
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
    buffer.retire(n);
  endfunction

  // All payload is sent and acknowledged. What is being packed belongs to the packer.
  virtual function bit is_idle();
    return buffer.n_outstanding() == 0 && buffer.next_state() != ualink_dl_replay_buffer::NEXT_READY;
  endfunction

  // Sends one flit. Payload is only allowed in DL Up. last_rx_seq is
  // Rx_last_seq_calc of the receive side. Returns 1 for a NOP Flit.
  virtual function bit send(bit payload_allowed, bit [8:0] last_rx_seq);
    ualink_dl_flit         flit;
    ualink_dl_replay_entry entry;
    bit                    is_nop;

    // 1. source
    if (payload_allowed && buffer.next_state() == ualink_dl_replay_buffer::NEXT_READY) begin
      tx_last_seq = ualink_dl_next_seq(tx_last_seq);   // the number is given here (6.6.6.1)
      entry       = buffer.commit(tx_last_seq);
      if (!$cast(flit, entry.flit.clone())) `uvm_fatal("DL_TX", "clone failed")
      n_payload++;
    end
    else begin
      flit    = ualink_dl_flit::type_id::create("nop");   // all bytes are 0
      flit.id = n_nop;
      is_nop  = 1;
      n_nop++;
    end

    // 2. header
    choose_header(flit, !is_nop, last_rx_seq);

    flit.set_crc(flit.calc_crc());
    `uvm_info("DL_TX", flit.convert2string(), UVM_HIGH)
    dl_ap.write(flit);
    return is_nop;
  endfunction

  protected virtual function void choose_header(ualink_dl_flit flit, bit payload, bit [8:0] last_rx_seq);
    ualink_dl_flit_hdr_t hdr = '0;
    ualink_dl_cmd_hdr_t  cmd = '0;

    tx_explicit_count--;
    if (tx_explicit_count <= 0) begin
      tx_explicit_count = UALINK_DL_EXPLICIT_INTERVAL;
      hdr.op      = UALINK_DL_OP_ORIGINAL;
      hdr.payload = payload;
      hdr.seq_no  = tx_last_seq;
      flit.set_hdr(hdr);
      n_explicit++;
    end
    else begin
      cmd.op          = UALINK_DL_OP_ACK;
      cmd.payload     = payload;
      cmd.ack_req_seq = last_rx_seq;
      cmd.seq_lo      = tx_last_seq[2:0];
      flit.set_cmd_hdr(cmd);
      n_acks++;
    end
    if (cov != null) cov.sample_tx(flit.get_hdr(), tx_last_seq);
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
    if (n > 0 && buffer.oldest_seq() != ualink_dl_next_seq(rx_last_ack))
      `uvm_error("DL_RULE", $sformatf("the oldest flit is %0d, but Rx_last_ack is %0d", buffer.oldest_seq(), rx_last_ack))
  endfunction

endclass: ualink_dl_tx_ctrl

`endif // UALINK_DL_TX_CTRL_SV
