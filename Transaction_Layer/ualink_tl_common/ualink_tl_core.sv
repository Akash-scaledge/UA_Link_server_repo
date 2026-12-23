`ifndef UALINK_TL_CORE_SV
`define UALINK_TL_CORE_SV

typedef class ualink_tl_link;

// ----------------------------------------------------------------------------
// ualink_tl_core : the TL without its UPLI side: TX, RX and flow control
//   tx_transactor.put(packet)      packets to the peer
//   tx_transactor.flit_ap          FLITs to the link
//   rx_transactor.flit_export      FLITs from the link
//   rx_transactor.pkt_ap           packets from the peer; whoever takes them calls
//   release_packet(packet)         when its receive buffer is free again
// ----------------------------------------------------------------------------
class ualink_tl_core extends uvm_component;

  `uvm_component_utils(ualink_tl_core)

  ualink_tl_config              cfg;     // set by the parent before build
  virtual ualink_upli_interface vif;     // clock and reset

  ualink_tl_tx_flit_transactor tx_transactor;
  ualink_tl_rx_flit_transactor rx_transactor;
  ualink_tl_credit_mgr         credit_mgr;

  function new(string name = "ualink_tl_core", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (cfg == null) cfg = ualink_tl_config::type_id::create("cfg");
    if (vif == null) `uvm_fatal(get_full_name(), "vif (clock and reset) not set")
    credit_mgr    = ualink_tl_credit_mgr::type_id::create("credit_mgr", this);
    tx_transactor = ualink_tl_tx_flit_transactor::type_id::create("tx_transactor", this);
    rx_transactor = ualink_tl_rx_flit_transactor::type_id::create("rx_transactor", this);
    credit_mgr.cfg    = cfg;
    tx_transactor.cfg = cfg;
    tx_transactor.crd = credit_mgr;
    tx_transactor.vif = vif;
    rx_transactor.cfg = cfg;
    rx_transactor.crd = credit_mgr;
  endfunction

  virtual function void start_of_simulation_phase(uvm_phase phase);
    super.start_of_simulation_phase(phase);
    do_reset();     // tests may change cfg until here
  endfunction

  virtual function void do_reset();
    credit_mgr.reset();
    tx_transactor.reset();
    rx_transactor.reset();
  endfunction

  virtual task run_phase(uvm_phase phase);
    forever begin
      @(negedge vif.upli_resetn);
      do_reset();
    end
  endtask

  virtual function void release_packet(ualink_tl_packet p);
    if (cfg.fc_enable) credit_mgr.release_packet(p);
  endfunction

endclass: ualink_tl_core

`endif // UALINK_TL_CORE_SV
