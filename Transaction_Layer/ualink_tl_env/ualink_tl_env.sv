`ifndef UALINK_TL_ENV_SV  
 `define UALINK_TL_ENV_SV

// ----------------------------------------------------------------------------
// ualink_tl_env : one Transaction Layer
//
//   app Requests  -> tl_rx_agent -> tx_adapter -> tl_core.tx_transactor -> FLITs out
//   app responses -> tl_tx_agent -> tx_adapter ->
//   FLITs in -> tl_core.rx_transactor -> rx_adapter -> req_ap (for tl_tx_agent)
//                                                      rsp_ap (for tl_rx_agent)
//   The parent env connects the FLITs of two TLs and runs the sequences that send
//   req_ap / rsp_ap on the agents.
// ----------------------------------------------------------------------------
 class ualink_tl_env extends uvm_env;
 `uvm_component_utils(ualink_tl_env)

   ualink_upli_env_config upli_cfg;//USED FOR DEBUG ONLY
   // From uvm_config_db "tl_cfg", otherwise created in build_phase; tests may change it
   // until end_of_elaboration
   ualink_tl_config       tl_cfg;

  // Agent handles
  ualink_upli_originator_agent tl_tx_agent;
  ualink_upli_completer_agent tl_rx_agent;

  // TX and RX transactors and flow control
  ualink_tl_core       tl_core;
  // UPLI <-> TL packets
  ualink_tl_tx_adapter tx_adapter;
  ualink_tl_rx_adapter rx_adapter;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if(!uvm_config_db#(ualink_upli_env_config)::get(this,"","tl_upli_cfg",upli_cfg))begin//USED FOR DEBUG ONLY
    `uvm_fatal(get_full_name(), "ualink_upli_env::build_phase | Didn't get ualink_upli_env_config form config_db");
  end
    tl_tx_agent   = ualink_upli_originator_agent::type_id::create("tl_tx_agent", this);
    tl_rx_agent   = ualink_upli_completer_agent::type_id::create("tl_rx_agent", this);
    uvm_config_db#(ualink_upli_config)::set(this,"tl_tx_agent","orig_cfg",upli_cfg.orig_cfg[0]);
    uvm_config_db#(ualink_upli_config)::set(this,"tl_rx_agent","comp_cfg",upli_cfg.comp_cfg[0]);
    uvm_config_db#(bit)::set(this,"tl_tx_agent","is_active",1);
    uvm_config_db#(bit)::set(this,"tl_rx_agent","is_active",1);
    tl_rx_agent.comp_vif = upli_cfg.upli_vif.get_completer_if(0); // receives app requests
    tl_tx_agent.orig_vif = upli_cfg.upli_vif.get_orignator_if(1); // issues requests to app

    if (!uvm_config_db#(ualink_tl_config)::get(this, "", "tl_cfg", tl_cfg))
      tl_cfg    = ualink_tl_config::type_id::create("tl_cfg");
    tl_core     = ualink_tl_core::type_id::create("tl_core", this);
    tl_core.cfg = tl_cfg;
    tl_core.vif = upli_cfg.upli_vif;
    tx_adapter  = ualink_tl_tx_adapter::type_id::create("tx_adapter", this);
    rx_adapter  = ualink_tl_rx_adapter::type_id::create("rx_adapter", this);
    tx_adapter.core = tl_core;
    rx_adapter.core = tl_core;
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    tl_core.rx_transactor.pkt_ap.connect(rx_adapter.pkt_export);
    // they show when a received packet is out on UPLI and its buffer is free
    tl_tx_agent.orig_monitor.orig_mon_ap.connect(rx_adapter.orig_mon_export);
    tl_rx_agent.comp_monitor.comp_mon_ap.connect(rx_adapter.comp_mon_export);
  endfunction

 endclass
`endif // UALINK_TL_ENV_SV
