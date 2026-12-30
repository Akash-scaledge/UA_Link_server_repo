`ifndef UALINK_TL_ENV_SV  
 `define UALINK_TL_ENV_SV

// ----------------------------------------------------------------------------
// ualink_tl_env : one Transaction Layer
//
//   One TL core with its adapters per port (spec 2.5). The ports share the UPLI agents;
//   port_core[0], port_tx[0], port_rx[0] and the first tl_cfg are also tl_core, tx_adapter,
//   rx_adapter and tl_cfg.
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
   // until end_of_elaboration. Ports 1 to 3: "tl_cfg_1" to "tl_cfg_3", see port_core[p].cfg
   ualink_tl_config       tl_cfg;

  // Agent handles
  ualink_upli_originator_agent tl_tx_agent;
  ualink_upli_completer_agent tl_rx_agent;

  // TX and RX transactors and flow control
  ualink_tl_core       tl_core;
  // UPLI <-> TL packets
  ualink_tl_tx_adapter tx_adapter;
  ualink_tl_rx_adapter rx_adapter;
  // The same per port
  ualink_tl_core       port_core[];
  ualink_tl_tx_adapter port_tx[];
  ualink_tl_rx_adapter port_rx[];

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

    port_core = new[upli_cfg.orig_cfg[0].num_ports()];
    port_tx   = new[port_core.size()];
    port_rx   = new[port_core.size()];
    foreach (port_core[p]) begin
      ualink_tl_config c;
      string           suffix = (p == 0) ? "" : $sformatf("_%0d", p);
      if (!uvm_config_db#(ualink_tl_config)::get(this, "", {"tl_cfg", suffix}, c))
        c = ualink_tl_config::type_id::create({"tl_cfg", suffix});
      port_core[p]       = ualink_tl_core::type_id::create({"tl_core", suffix}, this);
      port_core[p].cfg   = c;
      port_core[p].vif   = upli_cfg.upli_vif;
      port_tx[p]         = ualink_tl_tx_adapter::type_id::create({"tx_adapter", suffix}, this);
      port_tx[p].core    = port_core[p];
      port_tx[p].port_id = p;
      port_rx[p]         = ualink_tl_rx_adapter::type_id::create({"rx_adapter", suffix}, this);
      port_rx[p].core    = port_core[p];
      port_rx[p].port_id = p;
    end
    tl_core    = port_core[0];
    tl_cfg     = tl_core.cfg;
    tx_adapter = port_tx[0];
    rx_adapter = port_rx[0];
  endfunction

  function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    foreach (port_core[p]) begin
      port_core[p].rx_transactor.pkt_ap.connect(port_rx[p].pkt_export);
      // they show when a received packet is out on UPLI and its buffer is free
      tl_tx_agent.orig_monitor.orig_mon_ap.connect(port_rx[p].orig_mon_export);
      tl_rx_agent.comp_monitor.comp_mon_ap.connect(port_rx[p].comp_mon_export);
    end
  endfunction

 endclass
`endif // UALINK_TL_ENV_SV
