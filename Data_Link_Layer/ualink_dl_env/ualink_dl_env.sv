`ifndef UALINK_DL_ENV_SV
`define UALINK_DL_ENV_SV

`uvm_analysis_imp_decl(_dl_cb_send)
`uvm_analysis_imp_decl(_dl_cb_receive)
`uvm_analysis_imp_decl(_dl_cb_deliver)
`uvm_analysis_imp_decl(_dl_cb_status)

// ----------------------------------------------------------------------------
// ualink_dl_env : one reusable Data Link endpoint
//
//   tl_tx_export  <- the TL's flit_ap          (ualink_tl_transaction)
//   tl_rx_ap      -> rebuilt TL Flits          (ualink_dl_tl_flit)
//   dl_tx_ap      -> DL Flits for the PL       (ualink_dl_flit)
//   dl_rx_export  <- DL Flits from the PL      (ualink_dl_flit)
//
// Release 2 mode (cfg.llr_enable) adds NOP Flits, the DL link states and link level
// replay. It has three more ports, which may stay unconnected:
//   tl_put_export  <- TL Flits, instead of tl_tx_export. try_put() returns 0 while the
//                     DL cannot take one, so the TL is stalled as in spec 6.6.1.
//   rs_ind_export  <- indications of the RS     (ualink_dl_rs_item)
//   link_status_ap -> changes of the link state (ualink_dl_link_status)
//
// The integration team creates the endpoints and connects them, for example:
//   dl_a.dl_tx_ap.connect(dl_b.dl_rx_export);
//   dl_b.dl_tx_ap.connect(dl_a.dl_rx_export);
//
// Objects must not be changed after they were written to a port. Clone them.
// ----------------------------------------------------------------------------
class ualink_dl_env extends uvm_env;

  `uvm_component_utils(ualink_dl_env)
  `uvm_register_cb(ualink_dl_env, ualink_dl_callback)

  ualink_dl_config cfg;

  uvm_analysis_export #(ualink_tl_transaction) tl_tx_export;
  uvm_analysis_port   #(ualink_dl_tl_flit)     tl_rx_ap;
  uvm_analysis_port   #(ualink_dl_flit)        dl_tx_ap;
  uvm_analysis_export #(ualink_dl_flit)        dl_rx_export;

  // Release 2 mode. In Release 1 mode rs_ind_export is null and link_status_ap silent.
  uvm_analysis_export #(ualink_dl_rs_item)     rs_ind_export;
  uvm_analysis_port   #(ualink_dl_link_status) link_status_ap;
  uvm_nonblocking_put_imp #(ualink_tl_transaction, ualink_dl_env) tl_put_export;

  ualink_dl_tx_agent   tx_agent;
  ualink_dl_rx_agent   rx_agent;
  ualink_dl_tx_checker tx_checker;     // null when cfg.checker_enable is 0
  ualink_dl_coverage   coverage;       // null when cfg.coverage_enable is 0

  // Release 2 mode, otherwise null
  ualink_dl_slot_engine  slot_engine;
  ualink_dl_link_state   link_state;
  ualink_dl_llr_coverage llr_coverage;
  ualink_dl_llr_checker  llr_checker;  // takes the place of tx_checker
  ualink_dl_slot_info    slot_info;    // may be replaced before connect_phase by a PL or a model

  // The flits pass through these on their way from and to the ports, for the callbacks
  protected uvm_analysis_imp_dl_cb_send    #(ualink_dl_flit,        ualink_dl_env) m_send_imp;
  protected uvm_analysis_imp_dl_cb_receive #(ualink_dl_flit,        ualink_dl_env) m_receive_imp;
  protected uvm_analysis_imp_dl_cb_deliver #(ualink_dl_tl_flit,     ualink_dl_env) m_deliver_imp;
  protected uvm_analysis_imp_dl_cb_status  #(ualink_dl_link_status, ualink_dl_env) m_status_imp;
  protected uvm_analysis_port              #(ualink_dl_flit)                       m_receive_ap;

  function new(string name = "ualink_dl_env", uvm_component parent = null);
    super.new(name, parent);
    tl_tx_export   = new("tl_tx_export", this);
    tl_rx_ap       = new("tl_rx_ap", this);
    dl_tx_ap       = new("dl_tx_ap", this);
    dl_rx_export   = new("dl_rx_export", this);
    link_status_ap = new("link_status_ap", this);
    tl_put_export  = new("tl_put_export", this);
    m_send_imp     = new("m_send_imp", this);
    m_receive_imp  = new("m_receive_imp", this);
    m_deliver_imp  = new("m_deliver_imp", this);
    m_status_imp   = new("m_status_imp", this);
    m_receive_ap   = new("m_receive_ap", this);
  endfunction

  // --------------------------------------------------------------------------
  // Callbacks, see ualink_dl_callback. They get a copy, because the checkers and
  // recorders of the same flit keep the object.
  // --------------------------------------------------------------------------
  virtual function void write_dl_cb_send(ualink_dl_flit t);
    ualink_dl_flit flit;
    bit            drop;
    if (!$cast(flit, t.clone())) `uvm_fatal("DL_ENV", "clone failed")
    `uvm_do_callbacks(ualink_dl_env, ualink_dl_callback, pre_send_flit(this, flit, drop))
    if (!drop) dl_tx_ap.write(flit);
  endfunction

  virtual function void write_dl_cb_receive(ualink_dl_flit t);
    ualink_dl_flit flit;
    bit            drop;
    if (!$cast(flit, t.clone())) `uvm_fatal("DL_ENV", "clone failed")
    `uvm_do_callbacks(ualink_dl_env, ualink_dl_callback, pre_receive_flit(this, flit, drop))
    if (!drop) m_receive_ap.write(flit);
  endfunction

  virtual function void write_dl_cb_deliver(ualink_dl_tl_flit t);
    ualink_dl_tl_flit flit;
    bit               drop;
    if (!$cast(flit, t.clone())) `uvm_fatal("DL_ENV", "clone failed")
    `uvm_do_callbacks(ualink_dl_env, ualink_dl_callback, pre_deliver_tl_flit(this, flit, drop))
    if (!drop) tl_rx_ap.write(flit);
  endfunction

  virtual function void write_dl_cb_status(ualink_dl_link_status t);
    `uvm_do_callbacks(ualink_dl_env, ualink_dl_callback, link_changed(this, t))
  endfunction

  virtual function void build_phase(uvm_phase phase);
    string problem;
    super.build_phase(phase);
    if (cfg == null && !uvm_config_db#(ualink_dl_config)::get(this, "", "cfg", cfg)) begin
      cfg = ualink_dl_config::type_id::create("cfg");
      `uvm_info("DL_CFG", "no ualink_dl_config given, using the defaults", UVM_LOW)
    end
    problem = cfg.validate();
    if (problem != "") `uvm_fatal("DL_CFG", problem)

    tx_agent     = ualink_dl_tx_agent::type_id::create("tx_agent", this);
    rx_agent     = ualink_dl_rx_agent::type_id::create("rx_agent", this);
    tx_agent.cfg = cfg;
    rx_agent.cfg = cfg;
    if (cfg.checker_enable && !cfg.llr_enable) tx_checker  = ualink_dl_tx_checker::type_id::create("tx_checker", this);
    if (cfg.checker_enable && cfg.llr_enable)  llr_checker = ualink_dl_llr_checker::type_id::create("llr_checker", this);
    if (cfg.coverage_enable) coverage   = ualink_dl_coverage::type_id::create("coverage", this);
    if (cfg.llr_enable) begin
      rs_ind_export   = new("rs_ind_export", this);
      slot_engine     = ualink_dl_slot_engine::type_id::create("slot_engine", this);
      link_state      = ualink_dl_link_state::type_id::create("link_state", this);
      slot_engine.cfg = cfg;
      link_state.cfg  = cfg;
      if (cfg.coverage_enable) llr_coverage = ualink_dl_llr_coverage::type_id::create("llr_coverage", this);
      if (slot_info == null) begin
        slot_info            = ualink_dl_slot_info::type_id::create("slot_info");
        slot_info.interleave = cfg.cw_interleave;
      end
      link_state.clear_state();
    end
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    tl_tx_export.connect(tx_agent.tl_export);
    tx_agent.dl_ap.connect(m_send_imp);               // -> dl_tx_ap
    dl_rx_export.connect(m_receive_imp);              // -> m_receive_ap
    m_receive_ap.connect(rx_agent.dl_export);
    rx_agent.tl_ap.connect(m_deliver_imp);            // -> tl_rx_ap
    if (tx_checker != null) begin
      tx_agent.accepted_ap.connect(tx_checker.tl_imp);
      tx_agent.dl_ap.connect(tx_checker.dl_imp);
    end
    if (coverage != null) begin
      tx_agent.dl_ap.connect(coverage.analysis_export);
      if (rx_agent.gate != null) rx_agent.gate.cov = coverage;
    end
    if (cfg.llr_enable) begin
      rs_ind_export.connect(rx_agent.rs_export);
      slot_engine.status_ap.connect(link_status_ap);
      slot_engine.status_ap.connect(m_status_imp);
      slot_engine.tx_agent     = tx_agent;
      slot_engine.rx_agent     = rx_agent;
      slot_engine.link_state   = link_state;
      slot_engine.slot_info    = slot_info;
      slot_engine.checker_llr  = llr_checker;
      slot_engine.coverage     = coverage;
      slot_engine.llr_coverage = llr_coverage;
      tx_agent.tx_ctrl.cov     = llr_coverage;
      rx_agent.rx_ctrl.cov     = llr_coverage;
      rx_agent.rx_ctrl.tx_ctrl = tx_agent.tx_ctrl;
      if (llr_checker != null) begin
        llr_checker.cfg = cfg;
        tx_agent.accepted_ap.connect(llr_checker.tl_imp);
        tx_agent.dl_ap.connect(llr_checker.dl_imp);
        m_receive_ap.connect(llr_checker.rx_imp);
      end
    end
  endfunction

  // --------------------------------------------------------------------------
  // For tests and the integration team
  // --------------------------------------------------------------------------
  // Nothing is waiting, being packed or half received.
  virtual function bit is_idle();
    return tx_agent.is_idle() && rx_agent.is_idle();
  endfunction

  // Returns when the endpoint was idle for two DL Flit times.
  virtual task wait_idle();
    int unsigned idle_ticks = 0;
    while (idle_ticks < 20) begin
      #(cfg.tick_ps * 1ps);
      idle_ticks = is_idle() ? idle_ticks + 1 : 0;
    end
  endtask

  // Release 2 mode: the enable of the higher layer (spec 6.7.1.2). It is needed again
  // after every link down. Call it when both ends are in DL Idle and no DL Flit is on
  // the link any more, because the two ends do not agree on a new start otherwise.
  virtual function void enable();
    if (link_state != null) link_state.enable();
  endfunction

  // Release 2 mode: an error containment event takes the link down (spec 6.7.4)
  virtual function void error_containment();
    if (link_state != null) link_state.error_containment();
  endfunction

  virtual function bit is_link_up();
    return link_state != null && link_state.is_up();
  endfunction

  // For tl_put_export. Returns 1 when the TL Flit was taken. After 0 the TL keeps it and
  // tries again later.
  virtual function bit try_put(ualink_tl_transaction t);
    return tx_agent.try_put(t, is_link_up());
  endfunction

  virtual function bit can_put();
    return tx_agent.can_put(is_link_up());
  endfunction

  // The receiver stopped after an error and waits for reinit().
  virtual function bit is_halted();
    return rx_agent.is_halted();
  endfunction

  // Back to the state after start-up; flits still inside are lost. Stop the TL
  // traffic first, and call this for both ends of the link in the same time step.
  // Otherwise the sequence numbers of the two ends no longer match.
  virtual function void reinit();
    `uvm_info("DL_REINIT", "endpoint reinitialized", UVM_LOW)
    if (slot_engine != null) slot_engine.stop_thread();
    tx_agent.stop_threads();
    rx_agent.stop_threads();
    tx_agent.clear_fifos();
    rx_agent.clear_fifos();
    if (tx_checker != null)  tx_checker.reset();
    if (llr_checker != null) llr_checker.reset();
    if (coverage != null)   coverage.reset();
    if (cfg.llr_enable) begin
      link_state.clear_state();
      slot_info.restart();
    end
    tx_agent.start_threads();
    rx_agent.start_threads();
    if (slot_engine != null) slot_engine.start_thread();
  endfunction

  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (!tx_agent.is_idle())
      `uvm_error("DL_END", $sformatf("transmit path still holds TL Flits: %0d in tl_in_fifo, %0d in tl_tx_fifo, %0d DL Flits not acknowledged",
                                     tx_agent.tl_in_fifo.used(), tx_agent.tl_tx_fifo.used(),
                                     (tx_agent.tx_ctrl == null) ? 0 : tx_agent.tx_ctrl.n_outstanding()))
    if (!rx_agent.is_idle())
      `uvm_error("DL_END", "receive path still holds an incomplete TL Flit or unread DL Flits")
    if ((tx_checker != null && !tx_checker.is_idle()) || (llr_checker != null && !llr_checker.is_idle()))
      `uvm_error("DL_END", "accepted TL Flits are missing from the transmitted DL Flits")
  endfunction

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("DL_STATS", $sformatf("TX: %0d TL Flits in %0d DL Flits, %0d TL items rejected, tl_in_fifo peak %0d",
                                    tx_agent.packer.n_tl_flits, tx_agent.packer.n_dl_flits,
                                    tx_agent.adapter.n_rejected, tx_agent.max_tl_in_level), UVM_LOW)
    if (cfg.llr_enable) begin
      report_llr();
      return;
    end
    `uvm_info("DL_STATS", $sformatf("RX: %0d TL Flits from %0d good DL Flits, %0d CRC / %0d header / %0d sequence errors, %0d NOP, %0d dropped%s",
                                    rx_agent.unpacker.n_tl_flits, rx_agent.gate.n_good, rx_agent.gate.n_bad_crc,
                                    rx_agent.gate.n_bad_hdr, rx_agent.gate.n_bad_seq, rx_agent.gate.n_nop,
                                    rx_agent.gate.n_dropped, is_halted() ? ", HALTED" : ""), UVM_LOW)
  endfunction

  protected virtual function void report_llr();
    ualink_dl_tx_ctrl tx = tx_agent.tx_ctrl;
    ualink_dl_rx_ctrl rx = rx_agent.rx_ctrl;
    `uvm_info("DL_STATS", $sformatf("TX: %0d new, %0d replayed, %0d NOP Flits; headers: %0d Explicit, %0d Ack, %0d Replay Request; %0d replays; %0d TL Flits not acknowledged at link down",
                                    tx.n_payload, tx.n_replayed, tx.n_nop, tx.n_explicit, tx.n_acks, tx.n_requests, tx.n_replays,
                                    slot_engine.n_lost), UVM_LOW)
    `uvm_info("DL_STATS", $sformatf("Tx replay buffer: at most %0d of %0d entries used, no space in %0d flit times; Rx replay buffer: at most %0d used",
                                    tx.buffer.max_outstanding, cfg.replay_depth, tx.n_full, rx_agent.rx_buffer.max_used), UVM_LOW)
    `uvm_info("DL_STATS", $sformatf("RX: %0d TL Flits; %0d payload and %0d NOP Flits accepted, %0d dropped, %0d CRC errors, %0d illegal headers, %0d ignored while link down",
                                    rx_agent.unpacker.n_tl_flits, rx.n_payload, rx.n_nop, rx.n_dropped, rx.n_bad_crc, rx.n_bad_hdr,
                                    slot_engine.n_ignored), UVM_LOW)
    `uvm_info("DL_STATS", $sformatf("RX: replay state entered %0d times, limit reached %0d times; Acks: %0d received, %0d ignored; Replay Requests: %0d received, %0d ignored by the window, %0d by their number",
                                    rx.n_replay_entries, rx.n_limit, rx.n_acks, rx.n_acks_ignored, rx.n_requests,
                                    rx.n_requests_window, rx.n_requests_ignored), UVM_LOW)
    if (cfg.ack_time_out != 0)
      `uvm_info("DL_STATS", $sformatf("Test setting: ack timeout of %0d flit times instead of 1 ms", cfg.ack_time_out), UVM_LOW)
  endfunction

endclass: ualink_dl_env

typedef uvm_callbacks #(ualink_dl_env, ualink_dl_callback) ualink_dl_cbs;

`endif // UALINK_DL_ENV_SV
