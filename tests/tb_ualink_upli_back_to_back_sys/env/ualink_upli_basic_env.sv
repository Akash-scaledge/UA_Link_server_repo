
`ifndef UALINK_upli_basic_env_SV
`define UALINK_upli_basic_env_SV

class ualink_upli_basic_env extends uvm_env;

  `uvm_component_utils(ualink_upli_basic_env)

  ualink_upli_cust_config upli_cfg;

  ualink_upli_env upli_env;
  ualink_tl_env tl_env;

  // [p2p] Accelerator B stack, TL-A <-> TL-B
  ualink_upli_cust_config upli_cfg_b;
  ualink_upli_cust_config tl_cfg;
  ualink_upli_cust_config tl_cfg_b;
  ualink_upli_env         upli_env_b;
  ualink_tl_env           tl_env_b;
  // Packets waiting to be sent on UPLI by a TL. In FLIT mode they come from its own
  // RX adapter, in pass-through mode directly from the peer TL.
  uvm_tlm_analysis_fifo #(ualink_upli_completer_transaction) a2b_req_fifo;  // to TL-B originator: A's requests
  uvm_tlm_analysis_fifo #(ualink_upli_orignator_transaction) b2a_rsp_fifo;  // to TL-A completer:  B's responses
  uvm_tlm_analysis_fifo #(ualink_upli_completer_transaction) b2a_req_fifo;  // to TL-A originator: B's requests
  uvm_tlm_analysis_fifo #(ualink_upli_orignator_transaction) a2b_rsp_fifo;  // to TL-B completer:  A's responses

  // FLIT mode (default): the TLs exchange 64-byte FLITs over these two links.
  // +TL_PASSTHROUGH=1: the TLs hand over whole UPLI transactions, no FLITs.
  ualink_tl_link tl_link_a2b, tl_link_b2a;
  bit            tl_passthrough = 0;

  // [upli-trace] transaction log: one logger per link, each fed by the
  //              originator-side monitor, which sees all 8 channels of the link
  ualink_upli_txn_logger  trace_a0, trace_a1, trace_b0, trace_b1;
  // [upli-sb] write/read data integrity scoreboards, one per direction:
  //           sb_a2b: A's requests (A0) -> B's completer (B1), B's memory
  //           sb_b2a: B's requests (B0) -> A's completer (A1), A's memory
  ualink_upli_scoreboard  sb_a2b, sb_b2a;

  function ualink_upli_txn_logger make_trace(string inst, string link, string orig, string comp,
                                             string fname);
    make_trace = ualink_upli_txn_logger::type_id::create(inst, this);
    make_trace.link_name = link;
    make_trace.orig_name = orig;
    make_trace.comp_name = comp;
    make_trace.file_name = fname;
  endfunction
  extern virtual function void connect_phase(uvm_phase phase);
  extern virtual task run_phase(uvm_phase phase);
  extern virtual function void check_phase(uvm_phase phase);

  extern function new(string name = "ualink_upli_basic_env", uvm_component parent);

  extern virtual function void build_phase(uvm_phase phase);

endclass: ualink_upli_basic_env

function ualink_upli_basic_env::new(string name = "ualink_upli_basic_env", uvm_component parent);

  super.new(name, parent);

endfunction: new

function void ualink_upli_basic_env::build_phase(uvm_phase phase);
  int unsigned v;

  super.build_phase(phase);

  upli_env = ualink_upli_env::type_id::create("upli_env", this);
  //   $display("UPLI_ENV OBJ CREATED IN BASIC ENV");         //USED FOR DEBUG
  tl_env = ualink_tl_env::type_id::create("tl_env", this);
  if(!uvm_config_db#(ualink_upli_cust_config)::get(this,"","upli_cfg",upli_cfg))begin
    `uvm_fatal(get_full_name(), "ualink_upli_basic_env::build_phase | Didn't get ualink_upli_cust_config form config_db");
  end

  uvm_config_db#(ualink_upli_env_config)::set(this,"upli_env","upli_cfg",upli_cfg);
  // [p2p] TL agents use their own configs (m_tl_cfg / m_tl_cfg_b from the test)
  if (!uvm_config_db#(ualink_upli_cust_config)::get(this, "", "tl_cfg", tl_cfg))
    tl_cfg = upli_cfg;   // older tests: fall back to the shared config
  uvm_config_db#(ualink_upli_env_config)::set(this,"tl_env","tl_upli_cfg",tl_cfg);

  upli_env_b = ualink_upli_env::type_id::create("upli_env_b", this);
  tl_env_b   = ualink_tl_env::type_id::create("tl_env_b", this);
  if (!uvm_config_db#(ualink_upli_cust_config)::get(this, "", "upli_cfg_b", upli_cfg_b))
    `uvm_fatal(get_full_name(), "Didn't get upli_cfg_b (Accelerator B config) from config_db")
  if (!uvm_config_db#(ualink_upli_cust_config)::get(this, "", "tl_cfg_b", tl_cfg_b))
    tl_cfg_b = upli_cfg_b;
  uvm_config_db#(ualink_upli_env_config)::set(this,"upli_env_b","upli_cfg",upli_cfg_b);
  uvm_config_db#(ualink_upli_env_config)::set(this,"tl_env_b","tl_upli_cfg",tl_cfg_b);

  // [upli-trace] upli_A2B.log: A's requests and B's responses (links A0, B1)
  //              upli_B2A.log: B's requests and A's responses (links B0, A1)
  trace_a0 = make_trace("trace_a0", "A0", "AppA", "TL-A", "upli_A2B.log");
  trace_b1 = make_trace("trace_b1", "B1", "TL-B", "AppB", "upli_A2B.log");
  trace_b0 = make_trace("trace_b0", "B0", "AppB", "TL-B", "upli_B2A.log");
  trace_a1 = make_trace("trace_a1", "A1", "TL-A", "AppA", "upli_B2A.log");

  // [upli-sb] scoreboards
  sb_a2b = ualink_upli_scoreboard::type_id::create("sb_a2b", this);
  sb_a2b.dir_name = "A->B";  sb_a2b.req_link_name = "A0";  sb_a2b.tgt_link_name = "B1";
  sb_b2a = ualink_upli_scoreboard::type_id::create("sb_b2a", this);
  sb_b2a.dir_name = "B->A";  sb_b2a.req_link_name = "B0";  sb_b2a.tgt_link_name = "A1";

  a2b_req_fifo = new("a2b_req_fifo", this);
  b2a_rsp_fifo = new("b2a_rsp_fifo", this);
  b2a_req_fifo = new("b2a_req_fifo", this);
  a2b_rsp_fifo = new("a2b_rsp_fifo", this);

  if ($value$plusargs("TL_PASSTHROUGH=%d", v)) tl_passthrough = (v != 0);
  if (tl_passthrough)
    `uvm_info("TL_LINK", "TL_PASSTHROUGH=1: no FLITs, UPLI transactions go directly from TL to TL", UVM_LOW)
  else begin
    tl_link_a2b = ualink_tl_link::type_id::create("tl_link_a2b", this);
    tl_link_a2b.vif       = tl_cfg.upli_vif;
    tl_link_a2b.file_name = "tl_A2B.log";
    tl_link_b2a = ualink_tl_link::type_id::create("tl_link_b2a", this);
    tl_link_b2a.vif       = tl_cfg_b.upli_vif;
    tl_link_b2a.file_name = "tl_B2A.log";
  end

endfunction: build_phase

// [p2p] TL-A <-> TL-B connections
function void ualink_upli_basic_env::connect_phase(uvm_phase phase);
  super.connect_phase(phase);
  if (tl_passthrough) begin
    tl_env.tl_rx_agent.comp_driver.req_out_ap.connect(a2b_req_fifo.analysis_export);
    tl_env_b.tl_tx_agent.orig_driver.rsp_out_ap.connect(b2a_rsp_fifo.analysis_export);
    tl_env_b.tl_rx_agent.comp_driver.req_out_ap.connect(b2a_req_fifo.analysis_export);
    tl_env.tl_tx_agent.orig_driver.rsp_out_ap.connect(a2b_rsp_fifo.analysis_export);
    tl_env.tl_cfg.fc_enable   = 0;   // no FLITs, nothing to control
    tl_env_b.tl_cfg.fc_enable = 0;
  end
  else begin
    // UPLI -> TL packets
    tl_env.tl_rx_agent.comp_driver.req_out_ap.connect(tl_env.tx_adapter.req_export);
    tl_env.tl_tx_agent.orig_driver.rsp_out_ap.connect(tl_env.tx_adapter.rsp_export);
    tl_env_b.tl_rx_agent.comp_driver.req_out_ap.connect(tl_env_b.tx_adapter.req_export);
    tl_env_b.tl_tx_agent.orig_driver.rsp_out_ap.connect(tl_env_b.tx_adapter.rsp_export);
    // FLITs
    tl_env.tl_core.tx_transactor.flit_ap.connect(tl_link_a2b.flit_export);
    tl_link_a2b.flit_ap.connect(tl_env_b.tl_core.rx_transactor.flit_export);
    tl_env_b.tl_core.tx_transactor.flit_ap.connect(tl_link_b2a.flit_export);
    tl_link_b2a.flit_ap.connect(tl_env.tl_core.rx_transactor.flit_export);
    // TL packets -> UPLI
    tl_env_b.rx_adapter.req_ap.connect(a2b_req_fifo.analysis_export);
    tl_env_b.rx_adapter.rsp_ap.connect(a2b_rsp_fifo.analysis_export);
    tl_env.rx_adapter.req_ap.connect(b2a_req_fifo.analysis_export);
    tl_env.rx_adapter.rsp_ap.connect(b2a_rsp_fifo.analysis_export);
  end
  // [upli-trace] each link observed once, from its originator-side monitor
  if (upli_env.upli_orignator_agent.size() > 0)
    upli_env.upli_orignator_agent[0].orig_monitor.orig_mon_ap.connect(trace_a0.analysis_export);
  if (upli_env_b.upli_orignator_agent.size() > 0)
    upli_env_b.upli_orignator_agent[0].orig_monitor.orig_mon_ap.connect(trace_b0.analysis_export);
  tl_env.tl_tx_agent.orig_monitor.orig_mon_ap.connect(trace_a1.analysis_export);
  tl_env_b.tl_tx_agent.orig_monitor.orig_mon_ap.connect(trace_b1.analysis_export);
  // [mem-model] responses on B1 come from B's memory, on A1 from A's memory
  if (upli_cfg_b.comp_cfg.size() > 0) trace_b1.mem = upli_cfg_b.comp_cfg[0].mem;
  if (upli_cfg.comp_cfg.size()   > 0) trace_a1.mem = upli_cfg.comp_cfg[0].mem;
  // [upli-sb] requester side from the app originator monitor, target side
  //           from the peer app completer monitor; target memory for checks
  if (upli_env.upli_orignator_agent.size() > 0)
    upli_env.upli_orignator_agent[0].orig_monitor.orig_mon_ap.connect(sb_a2b.req_export);
  if (upli_env_b.upli_completer_agent.size() > 0)
    upli_env_b.upli_completer_agent[0].comp_monitor.comp_mon_ap.connect(sb_a2b.tgt_export);
  if (upli_cfg_b.comp_cfg.size() > 0) sb_a2b.tgt_cfg = upli_cfg_b.comp_cfg[0];
  if (upli_env_b.upli_orignator_agent.size() > 0)
    upli_env_b.upli_orignator_agent[0].orig_monitor.orig_mon_ap.connect(sb_b2a.req_export);
  if (upli_env.upli_completer_agent.size() > 0)
    upli_env.upli_completer_agent[0].comp_monitor.comp_mon_ap.connect(sb_b2a.tgt_export);
  if (upli_cfg.comp_cfg.size() > 0) sb_b2a.tgt_cfg = upli_cfg.comp_cfg[0];
endfunction: connect_phase

// [p2p] forwarding sequences run for the whole simulation (no objection)
task ualink_upli_basic_env::run_phase(uvm_phase phase);
  ualink_p2p_fwd_req_seq req_a2b, req_b2a;
  ualink_p2p_fwd_rsp_seq rsp_b2a, rsp_a2b;
  req_a2b = ualink_p2p_fwd_req_seq::type_id::create("req_a2b");  req_a2b.fifo = a2b_req_fifo;
  rsp_b2a = ualink_p2p_fwd_rsp_seq::type_id::create("rsp_b2a");  rsp_b2a.fifo = b2a_rsp_fifo;
  req_b2a = ualink_p2p_fwd_req_seq::type_id::create("req_b2a");  req_b2a.fifo = b2a_req_fifo;
  rsp_a2b = ualink_p2p_fwd_rsp_seq::type_id::create("rsp_a2b");  rsp_a2b.fifo = a2b_rsp_fifo;
  fork
    req_a2b.start(tl_env_b.tl_tx_agent.orig_sequencer);   // A's requests  -> out of TL-B
    rsp_b2a.start(tl_env.tl_rx_agent.comp_sequencer);     // B's responses -> out of TL-A
    req_b2a.start(tl_env.tl_tx_agent.orig_sequencer);     // B's requests  -> out of TL-A
    rsp_a2b.start(tl_env_b.tl_rx_agent.comp_sequencer);   // A's responses -> out of TL-B
  join_none
endtask: run_phase

// no packet may be half received and all TL credits must be accounted for
function void ualink_upli_basic_env::check_phase(uvm_phase phase);
  super.check_phase(phase);
  if (tl_passthrough) return;
  tl_link_a2b.check_direction(tl_env.tl_core,   tl_env_b.tl_core, tl_link_b2a);
  tl_link_b2a.check_direction(tl_env_b.tl_core, tl_env.tl_core,   tl_link_a2b);
endfunction: check_phase

`endif // UALINK_upli_basic_env_SV
