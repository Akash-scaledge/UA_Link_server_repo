`ifndef UALINK_DL_TX_AGENT_SV
`define UALINK_DL_TX_AGENT_SV

// ----------------------------------------------------------------------------
// Transmit path of one endpoint:
//   tl_export -> tl_in_fifo -> adapter -> tl_tx_fifo -> packer -> dl_ap
// Release 2 mode (cfg.llr_enable) has one more step at the end:
//   ... packer -> tx_ctrl (sequence number, header, CRC) -> dl_ap
//
// It has no sequencer or driver, because the DL has no pins.
// ----------------------------------------------------------------------------
class ualink_dl_tx_agent extends uvm_component;

  `uvm_component_utils(ualink_dl_tx_agent)

  ualink_dl_config cfg;

  uvm_analysis_export #(ualink_tl_transaction) tl_export;     // from the TL
  uvm_analysis_port   #(ualink_dl_flit)        dl_ap;         // to the PL
  uvm_analysis_port   #(ualink_dl_tl_flit)     accepted_ap;   // TL Flits given to the packer

  uvm_tlm_analysis_fifo #(ualink_tl_transaction) tl_in_fifo;  // unbounded, never blocks the TL
  uvm_tlm_fifo          #(ualink_dl_tl_flit)     tl_tx_fifo;  // bounded
  ualink_dl_tl_adapter                           adapter;
  ualink_dl_packer                               packer;
  ualink_dl_tx_ctrl                              tx_ctrl;     // null in Release 1 mode

  // watches the fill level of tl_in_fifo
  protected uvm_analysis_imp #(ualink_tl_transaction, ualink_dl_tx_agent) m_level_imp;
  protected bit m_warned;
  protected bit m_overflowed;
  int unsigned  max_tl_in_level;

  // Release 2 mode: the port that can refuse a TL Flit
  protected bit m_use_put, m_use_analysis;     // which input the TL uses
  protected bit m_in_put;
  int unsigned  n_refused;

  function new(string name = "ualink_dl_tx_agent", uvm_component parent = null);
    super.new(name, parent);
    tl_export   = new("tl_export", this);
    dl_ap       = new("dl_ap", this);
    accepted_ap = new("accepted_ap", this);
    m_level_imp = new("m_level_imp", this);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (cfg == null) `uvm_fatal("DL_CFG", "cfg must be set by ualink_dl_env")
    tl_in_fifo  = new("tl_in_fifo", this);
    tl_tx_fifo  = new("tl_tx_fifo", this, cfg.tl_tx_fifo_depth);
    adapter     = ualink_dl_tl_adapter::type_id::create("adapter", this);
    packer      = ualink_dl_packer::type_id::create("packer", this);
    adapter.cfg = cfg;
    packer.cfg  = cfg;
    if (cfg.llr_enable) tx_ctrl = ualink_dl_tx_ctrl::type_id::create("tx_ctrl", this);
    if (tx_ctrl != null) tx_ctrl.cfg = cfg;
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    tl_export.connect(tl_in_fifo.analysis_export);
    tl_in_fifo.put_ap.connect(m_level_imp);
    adapter.in_port.connect(tl_in_fifo.blocking_get_export);
    adapter.out_port.connect(tl_tx_fifo.blocking_put_export);
    packer.in_port.connect(tl_tx_fifo.get_peek_export);
    tl_tx_fifo.put_ap.connect(accepted_ap);
    if (tx_ctrl != null) tx_ctrl.dl_ap.connect(dl_ap);
    else                 packer.dl_ap.connect(dl_ap);
  endfunction

  // Called for every item that enters tl_in_fifo. The TL cannot be stalled through
  // an analysis port, so a high level is reported; the flits are all kept.
  virtual function void write(ualink_tl_transaction t);
    int unsigned level = tl_in_fifo.used();
    if (m_in_put) return;
    m_use_analysis = 1;
    check_inputs();
    if (level > max_tl_in_level) max_tl_in_level = level;
    if (level >= cfg.tl_in_error_level && !m_overflowed) begin
      m_overflowed = 1;
      `uvm_error("DL_OVERFLOW", $sformatf("%0d TL Flits are waiting in tl_in_fifo (limit %0d); the TL sends faster than the link. No flit is lost",
                                          level, cfg.tl_in_error_level))
    end
    else if (level >= cfg.tl_in_warn_level && !m_warned) begin
      m_warned = 1;
      `uvm_warning("DL_OVERFLOW", $sformatf("%0d TL Flits are waiting in tl_in_fifo", level))
    end
  endfunction

  // --------------------------------------------------------------------------
  // Release 2 mode, for ualink_dl_env.tl_put_export (spec 6.6.1, 6.6.6.5)
  // --------------------------------------------------------------------------
  // A TL Flit is taken only in DL Up, not during a replay, when the Tx replay buffer has
  // an entry for it, and when the small input stage in front of the packer has room.
  virtual function bit can_put(bit link_up);
    return link_up && tx_ctrl != null && tx_ctrl.has_space() && adapter.is_idle() &&
           tl_in_fifo.used() + tl_tx_fifo.used() < cfg.tl_tx_fifo_depth;
  endfunction

  virtual function bit try_put(ualink_tl_transaction t, bit link_up);
    m_use_put = 1;
    check_inputs();
    if (!can_put(link_up)) begin
      n_refused++;
      return 0;
    end
    m_in_put = 1;
    tl_in_fifo.analysis_export.write(t);
    m_in_put = 0;
    return 1;
  endfunction

  // The order of the TL Flits would be undefined with both inputs.
  protected function void check_inputs();
    if (m_use_put && m_use_analysis)
      `uvm_error("DL_TL_PORT", "the TL uses tl_tx_export and tl_put_export; connect only one of them")
    if (m_use_put && !cfg.llr_enable)
      `uvm_error("DL_TL_PORT", "tl_put_export needs cfg.llr_enable = 1")
  endfunction

  virtual function bit is_idle();
    return tl_in_fifo.is_empty() && adapter.is_idle() && tl_tx_fifo.is_empty() && packer.is_idle() &&
           (tx_ctrl == null || tx_ctrl.is_idle());
  endfunction

  virtual function void stop_threads();
    adapter.stop_thread();
    packer.stop_thread();
  endfunction

  virtual function void clear_fifos();
    tl_in_fifo.flush();
    tl_tx_fifo.flush();
    if (tx_ctrl != null) tx_ctrl.clear_state();
    m_warned     = 0;
    m_overflowed = 0;
  endfunction

  virtual function void start_threads();
    adapter.start_thread();
    packer.start_thread();
  endfunction

  // Release 2 mode, link down. Called by ualink_dl_slot_engine only.
  // was_up = 1: drops everything that was accepted from the TL and returns the number of
  // TL Flits that were not acknowledged. Some of them may still have arrived. Before DL Up nothing was packed, so waiting TL Flits are kept.
  virtual function int unsigned end_session(bit was_up);
    if (!was_up) begin
      tx_ctrl.clear_state();
      return 0;
    end
    end_session = tl_in_fifo.used() + tl_tx_fifo.used() + tx_ctrl.buffer.n_tl();
    if (!adapter.is_idle()) end_session++;     // waits for a place in tl_tx_fifo
    if (!packer.is_idle())  end_session++;     // carry-over
    stop_threads();
    clear_fifos();
    adapter.start_thread();
  endfunction

endclass: ualink_dl_tx_agent

`endif // UALINK_DL_TX_AGENT_SV
