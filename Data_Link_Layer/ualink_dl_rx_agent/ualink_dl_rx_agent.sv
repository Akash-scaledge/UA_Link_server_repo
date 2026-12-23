`ifndef UALINK_DL_RX_AGENT_SV
`define UALINK_DL_RX_AGENT_SV

// ----------------------------------------------------------------------------
// Receive path of one endpoint:
//   dl_export -> dl_rx_fifo -> gate (CRC, header, sequence) -> unpacker -> tl_ap
// ----------------------------------------------------------------------------
class ualink_dl_rx_agent extends uvm_component;

  `uvm_component_utils(ualink_dl_rx_agent)

  ualink_dl_config cfg;

  uvm_analysis_export #(ualink_dl_flit)    dl_export;       // from the PL
  uvm_analysis_port   #(ualink_dl_tl_flit) tl_ap;           // to the TL

  uvm_tlm_analysis_fifo #(ualink_dl_flit)  dl_rx_fifo;      // unbounded, read in zero time
  ualink_dl_rx_gate                        gate;
  ualink_dl_unpacker                       unpacker;

  function new(string name = "ualink_dl_rx_agent", uvm_component parent = null);
    super.new(name, parent);
    dl_export = new("dl_export", this);
    tl_ap     = new("tl_ap", this);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (cfg == null) `uvm_fatal("DL_CFG", "cfg must be set by ualink_dl_env")
    dl_rx_fifo = new("dl_rx_fifo", this);
    gate       = ualink_dl_rx_gate::type_id::create("gate", this);
    unpacker   = ualink_dl_unpacker::type_id::create("unpacker", this);
    gate.cfg   = cfg;
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    dl_export.connect(dl_rx_fifo.analysis_export);
    gate.in_port.connect(dl_rx_fifo.blocking_get_export);
    gate.good_ap.connect(unpacker.dl_imp);
    unpacker.tl_ap.connect(tl_ap);
  endfunction

  virtual function bit is_halted();
    return gate.is_halted();
  endfunction

  // A halted receiver discards everything, so it owes nothing.
  virtual function bit is_idle();
    return dl_rx_fifo.is_empty() && gate.is_idle() && (gate.is_halted() || unpacker.is_idle());
  endfunction

  virtual function void stop_threads();
    gate.stop_thread();
  endfunction

  virtual function void clear_fifos();
    dl_rx_fifo.flush();
    unpacker.clear_state();
  endfunction

  virtual function void start_threads();
    gate.start_thread();
  endfunction

endclass: ualink_dl_rx_agent

`endif // UALINK_DL_RX_AGENT_SV
