`ifndef UALINK_DL_TX_CTRL_SV
`define UALINK_DL_TX_CTRL_SV

// ----------------------------------------------------------------------------
// Transmit control in Release 2 mode. It has no thread: ualink_dl_slot_engine calls
// send() once per flit time, and send() makes two separate choices:
//   1. the source of the flit   (spec 6.6.6.6): payload that is ready, or a NOP
//   2. the header it carries    (spec 6.6.6.7): Explicit or Command
// Then it adds the CRC and publishes the flit.
//
// Milestone M1: new payload and NOP; Explicit and Ack headers.
//   Not yet: Tx replay buffer (M2), replayed payload and Replay Requests (M3).
// ----------------------------------------------------------------------------
class ualink_dl_tx_ctrl extends uvm_component;

  `uvm_component_utils(ualink_dl_tx_ctrl)

  uvm_analysis_port #(ualink_dl_flit) dl_ap;

  ualink_dl_llr_coverage cov;                      // null when coverage is off

  // Registers of spec 6.6.5, written only here
  protected bit [8:0] tx_last_seq       = UALINK_DL_SEQ_DEFAULT;
  protected int       tx_explicit_count = UALINK_DL_EXPLICIT_INTERVAL;

  protected ualink_dl_flit m_ready;                // packed, no sequence number yet
  protected int unsigned   m_ready_tl;             // TL Flits that depend on it

  // statistics
  int unsigned n_payload, n_nop, n_explicit, n_acks;

  function new(string name = "ualink_dl_tx_ctrl", uvm_component parent = null);
    super.new(name, parent);
    dl_ap = new("dl_ap", this);
  endfunction

  virtual function void clear_state();
    tx_last_seq       = UALINK_DL_SEQ_DEFAULT;
    tx_explicit_count = UALINK_DL_EXPLICIT_INTERVAL;
    m_ready           = null;
    m_ready_tl        = 0;
  endfunction

  virtual function void set_ready(ualink_dl_flit flit, int unsigned n_tl);
    if (m_ready != null) `uvm_fatal("DL_TX", "a payload is already waiting")
    m_ready    = flit;
    m_ready_tl = n_tl;
  endfunction

  virtual function bit has_ready();
    return m_ready != null;
  endfunction

  virtual function int unsigned n_ready_tl();
    return m_ready_tl;
  endfunction

  // Sends one flit. Payload is only allowed in DL Up. last_rx_seq is
  // Rx_last_seq_calc of the receive side. Returns 1 for a NOP Flit.
  virtual function bit send(bit payload_allowed, bit [8:0] last_rx_seq);
    ualink_dl_flit flit;
    bit            is_nop;

    // 1. source
    if (payload_allowed && m_ready != null) begin
      flit        = m_ready;
      m_ready     = null;
      m_ready_tl  = 0;
      tx_last_seq = ualink_dl_next_seq(tx_last_seq);   // the number is given here (6.6.6.1)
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

endclass: ualink_dl_tx_ctrl

`endif // UALINK_DL_TX_CTRL_SV
