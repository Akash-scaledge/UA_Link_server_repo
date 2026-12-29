`ifndef UALINK_DL_RX_AGENT_SV
`define UALINK_DL_RX_AGENT_SV

// ----------------------------------------------------------------------------
// Receive path of one endpoint:
//   dl_export -> dl_rx_fifo -> gate (CRC, header, sequence) -> unpacker -> tl_ap
// Release 2 mode (cfg.llr_enable):
//   dl_export, rs_export -> rx_queue -> rx_ctrl -> rx_buffer -> unpacker -> tl_ap
// ----------------------------------------------------------------------------
class ualink_dl_rx_agent extends uvm_component;

  `uvm_component_utils(ualink_dl_rx_agent)

  ualink_dl_config cfg;

  uvm_analysis_export #(ualink_dl_flit)    dl_export;       // from the PL
  uvm_analysis_port   #(ualink_dl_tl_flit) tl_ap;           // to the TL

  uvm_analysis_export #(ualink_dl_rs_item) rs_export;       // from the RS, Release 2 mode only

  // Release 1 mode, otherwise null
  uvm_tlm_analysis_fifo #(ualink_dl_flit)  dl_rx_fifo;      // unbounded, read in zero time
  ualink_dl_rx_gate                        gate;
  // Release 2 mode, otherwise null
  ualink_dl_rx_queue                       rx_queue;
  ualink_dl_rx_ctrl                        rx_ctrl;
  ualink_dl_rx_replay_buffer               rx_buffer;

  ualink_dl_unpacker                       unpacker;

  function new(string name = "ualink_dl_rx_agent", uvm_component parent = null);
    super.new(name, parent);
    dl_export = new("dl_export", this);
    tl_ap     = new("tl_ap", this);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (cfg == null) `uvm_fatal("DL_CFG", "cfg must be set by ualink_dl_env")
    unpacker = ualink_dl_unpacker::type_id::create("unpacker", this);
    if (cfg.llr_enable) begin
      rs_export = new("rs_export", this);
      rx_queue  = ualink_dl_rx_queue::type_id::create("rx_queue", this);
      rx_ctrl   = ualink_dl_rx_ctrl::type_id::create("rx_ctrl", this);
      rx_buffer = ualink_dl_rx_replay_buffer::type_id::create("rx_buffer", this);
      rx_buffer.cfg = cfg;
    end
    else begin
      dl_rx_fifo = new("dl_rx_fifo", this);
      gate       = ualink_dl_rx_gate::type_id::create("gate", this);
      gate.cfg   = cfg;
    end
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    if (cfg.llr_enable) begin
      dl_export.connect(rx_queue.flit_imp);
      rs_export.connect(rx_queue.rs_imp);
      rx_ctrl.good_ap.connect(rx_buffer.in_imp);
      rx_buffer.out_ap.connect(unpacker.dl_imp);
    end
    else begin
      dl_export.connect(dl_rx_fifo.analysis_export);
      gate.in_port.connect(dl_rx_fifo.blocking_get_export);
      gate.good_ap.connect(unpacker.dl_imp);
    end
    unpacker.tl_ap.connect(tl_ap);
  endfunction

  virtual function bit is_halted();
    return (gate != null) ? gate.is_halted() : rx_ctrl.is_stopped();
  endfunction

  // A halted receiver discards everything, so it owes nothing.
  virtual function bit is_idle();
    if (cfg.llr_enable) return rx_queue.is_idle() && rx_buffer.used() == 0 &&
                                (rx_ctrl.is_stopped() || unpacker.is_idle());
    return dl_rx_fifo.is_empty() && gate.is_idle() && (gate.is_halted() || unpacker.is_idle());
  endfunction

  virtual function void stop_threads();
    if (gate != null) gate.stop_thread();
  endfunction

  virtual function void clear_fifos();
    if (dl_rx_fifo != null) dl_rx_fifo.flush();
    if (rx_queue != null)   rx_queue.clear_state();
    if (rx_ctrl != null)    rx_ctrl.clear_state();
    if (rx_buffer != null)  rx_buffer.clear_state();
    unpacker.clear_state();
  endfunction

  virtual function void start_threads();
    if (gate != null) gate.start_thread();
  endfunction

  // Release 2 mode, link down. What is still in rx_queue arrived later and stays.
  // Called by ualink_dl_slot_engine only.
  virtual function void end_session();
    rx_ctrl.clear_state();
    rx_buffer.clear_state();
    unpacker.clear_state();
  endfunction

endclass: ualink_dl_rx_agent

`endif // UALINK_DL_RX_AGENT_SV
