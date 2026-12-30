`ifndef UALINK_STATION_ENV_SV
`define UALINK_STATION_ENV_SV

// ----------------------------------------------------------------------------
// ualink_station_env : one station of a device
//
//   upli_env  application side agents
//   tl_env    TL with its UPLI agents, one TL core per port
//   dl[p]     DL endpoint of port p
//
// ualink_upli_basic_env connects the ports of two stations with ualink_port_link.
// ----------------------------------------------------------------------------
class ualink_station_env extends uvm_env;

  `uvm_component_utils(ualink_station_env)

  // Set by ualink_device_env
  ualink_station_config cfg;
  bit                   tl_passthrough;
  string                label;            // device name in the logs, "A"
  string                file_label;       // device name in the log file names, "acc00A"

  ualink_upli_env       upli_env;
  ualink_tl_env         tl_env;
  ualink_dl_env         dl[];

  // Packets waiting to be sent on UPLI by the TL. In FLIT mode they come from its own
  // RX adapter, in pass-through mode directly from the peer TL.
  uvm_tlm_analysis_fifo #(ualink_upli_completer_transaction) req_fifo;   // peer's requests,  to the originator
  uvm_tlm_analysis_fifo #(ualink_upli_orignator_transaction) rsp_fifo;   // peer's responses, to the completer

  // [upli-trace] one logger per UPLI link, each fed by the originator-side monitor,
  //              which sees all 8 channels of the link
  ualink_upli_txn_logger trace_app;       // link 0: application -> TL
  ualink_upli_txn_logger trace_tl;        // link 1: TL -> application

  // [ports] checks the turns of the ports on each UPLI link
  ualink_upli_tdm_checker tdm_app;        // link 0
  ualink_upli_tdm_checker tdm_tl;         // link 1

  // [cov] functional coverage of each UPLI link
  ualink_upli_coverage cov_app;           // link 0
  ualink_upli_coverage cov_tl;            // link 1

  function new(string name = "ualink_station_env", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  function ualink_upli_txn_logger make_trace(string inst, string link, string orig, string comp, string roles);
    make_trace           = ualink_upli_txn_logger::type_id::create(inst, this);
    make_trace.link_name = link;
    make_trace.orig_name = orig;
    make_trace.comp_name = comp;
    make_trace.file_name = $sformatf("%s_s%0d_%s.log", file_label, cfg.id, roles);
    make_trace.station   = cfg.id;
  endfunction

  function ualink_upli_tdm_checker make_tdm(string inst, string link, virtual ualink_upli_orignator_interface vif);
    make_tdm           = ualink_upli_tdm_checker::type_id::create(inst, this);
    make_tdm.link_name = $sformatf("%s, station %0d", link, cfg.id);
    make_tdm.num_ports = cfg.app_cfg.orig_cfg[0].num_ports();
    make_tdm.vif       = vif;
  endfunction

  function ualink_upli_coverage make_cov(string inst, virtual ualink_upli_orignator_interface vif);
    make_cov           = ualink_upli_coverage::type_id::create(inst, this);
    make_cov.num_ports = cfg.app_cfg.orig_cfg[0].num_ports();
    make_cov.vif       = vif;
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (cfg.app_cfg.upli_vif == null || cfg.tl_upli_cfg.upli_vif == null)
      `uvm_fatal("SYS_CFG", {get_full_name(), ": this station has no UPLI interface, see ualink_station_config.set_vif()"})

    uvm_config_db#(ualink_upli_env_config)::set(this, "upli_env", "upli_cfg", cfg.app_cfg);
    uvm_config_db#(ualink_upli_env_config)::set(this, "tl_env", "tl_upli_cfg", cfg.tl_upli_cfg);
    foreach (cfg.port_cfg[p])
      uvm_config_db#(ualink_tl_config)::set(this, "tl_env", (p == 0) ? "tl_cfg" : $sformatf("tl_cfg_%0d", p), cfg.port_cfg[p].tl_cfg);
    upli_env = ualink_upli_env::type_id::create("upli_env", this);
    tl_env   = ualink_tl_env::type_id::create("tl_env", this);

    req_fifo = new("req_fifo", this);
    rsp_fifo = new("rsp_fifo", this);

    if (!tl_passthrough) begin
      dl = new[cfg.port_cfg.size()];
      foreach (dl[p]) begin
        dl[p]     = ualink_dl_env::type_id::create($sformatf("dl_%0d", p), this);
        dl[p].cfg = cfg.port_cfg[p].dl_cfg;
      end
    end

    trace_app = make_trace("trace_app", {label, "0"}, {"App", label}, {"TL-", label}, "origAPP");
    trace_tl  = make_trace("trace_tl",  {label, "1"}, {"TL-", label}, {"App", label}, "origTL");
    tdm_app   = make_tdm("tdm_app", {label, "0"}, cfg.app_cfg.upli_vif.get_orignator_if(0));
    tdm_tl    = make_tdm("tdm_tl",  {label, "1"}, cfg.app_cfg.upli_vif.get_orignator_if(1));
    cov_app   = make_cov("cov_app", cfg.app_cfg.upli_vif.get_orignator_if(0));
    cov_tl    = make_cov("cov_tl",  cfg.app_cfg.upli_vif.get_orignator_if(1));
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    foreach (tl_env.port_core[p]) begin
      if (tl_passthrough) tl_env.port_core[p].cfg.fc_enable = 0;   // no FLITs, nothing to control
      else begin
        // UPLI -> TL packets. Each adapter takes those of its own port.
        tl_env.tl_rx_agent.comp_driver.req_out_ap.connect(tl_env.port_tx[p].req_export);
        tl_env.tl_tx_agent.orig_driver.rsp_out_ap.connect(tl_env.port_tx[p].rsp_export);
        // TL packets -> UPLI
        tl_env.port_rx[p].req_ap.connect(req_fifo.analysis_export);
        tl_env.port_rx[p].rsp_ap.connect(rsp_fifo.analysis_export);
      end
    end
    // [upli-trace]
    upli_env.upli_orignator_agent[0].orig_monitor.orig_mon_ap.connect(trace_app.analysis_export);
    tl_env.tl_tx_agent.orig_monitor.orig_mon_ap.connect(trace_tl.analysis_export);
    // [mem-model] the application's completer answers link 1 from its memory
    trace_tl.mem = cfg.app_cfg.comp_cfg[0].mem;
    // [cov] sender and receiver of each link
    cov_app.orig_agent = upli_env.upli_orignator_agent[0];
    cov_app.comp_agent = tl_env.tl_rx_agent;
    cov_tl.orig_agent  = tl_env.tl_tx_agent;
    cov_tl.comp_agent  = upli_env.upli_completer_agent[0];
  endfunction

  // The TL sends what it received from its peer, for the whole simulation (no objection)
  virtual task run_phase(uvm_phase phase);
    ualink_p2p_fwd_req_seq req_seq = ualink_p2p_fwd_req_seq::type_id::create("req_seq");
    ualink_p2p_fwd_rsp_seq rsp_seq = ualink_p2p_fwd_rsp_seq::type_id::create("rsp_seq");
    req_seq.fifo = req_fifo;
    rsp_seq.fifo = rsp_fifo;
    fork
      req_seq.start(tl_env.tl_tx_agent.orig_sequencer);
      rsp_seq.start(tl_env.tl_rx_agent.comp_sequencer);
    join_none
  endtask

endclass: ualink_station_env

`endif // UALINK_STATION_ENV_SV
