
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

  // FLIT mode (default): the TLs exchange 64-byte FLITs over these two links. The links
  // send them through the DL:
  //   TL-A -> tl_link_a2b -> dl_a -> pl_a2b -> dl_b -> tl_link_a2b -> TL-B
  //   TL-B -> tl_link_b2a -> dl_b -> pl_b2a -> dl_a -> tl_link_b2a -> TL-A
  // +TL_PASSTHROUGH=1: the TLs hand over whole UPLI transactions, no FLITs.
  ualink_tl_link tl_link_a2b, tl_link_b2a;
  bit            tl_passthrough = 0;

  // [dl] one DL endpoint below each TL, with link level replay (DL Release 2). Every test
  // goes through it; only +TL_PASSTHROUGH=1 has no FLITs and so no DL. Test controls:
  //   +DL_CORRUPT_FLIT=<n>  a CRC error in payload DL Flit n of A -> B
  //   +DL_CORRUPT_RATE=<n>  CRC errors in n of 1000 DL Flits, both directions
  //   +DL_DELAY=<n>         n more flit times on the link, default 2
  ualink_dl_config     dl_cfg;
  ualink_dl_env        dl_a,   dl_b;
  ualink_dl_tb_cw_link pl_a2b, pl_b2a;   // stand in for the PL
  uvm_analysis_imp_dl_a2b #(ualink_dl_tl_flit, ualink_upli_basic_env) dl_a2b_imp;  // from dl_b
  uvm_analysis_imp_dl_b2a #(ualink_dl_tl_flit, ualink_upli_basic_env) dl_b2a_imp;  // from dl_a
  protected bit        m_drain_done;

  // [dl-log] text log of every DL Flit, one per direction: dl_A2B.log, dl_B2A.log
  ualink_dl_flit_logger dl_log_a2b, dl_log_b2a;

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
  // [dl-log]
  function ualink_dl_flit_logger make_dl_log(string inst, string snd, string rcv, string fname);
    make_dl_log = ualink_dl_flit_logger::type_id::create(inst, this);
    make_dl_log.snd_name     = snd;
    make_dl_log.rcv_name     = rcv;
    make_dl_log.file_name    = fname;
    make_dl_log.flit_time_ps = UALINK_DL_TICKS_PER_FLIT * dl_cfg.tick_ps;
  endfunction
  extern virtual function void connect_phase(uvm_phase phase);
  extern virtual task run_phase(uvm_phase phase);
  extern virtual function void check_phase(uvm_phase phase);

  extern function new(string name = "ualink_upli_basic_env", uvm_component parent);

  extern virtual function void build_phase(uvm_phase phase);

  // [dl]
  extern virtual function void build_dl();
  extern virtual function void connect_dl();
  extern virtual function void write_dl_a2b(ualink_dl_tl_flit f);
  extern virtual function void write_dl_b2a(ualink_dl_tl_flit f);
  extern virtual task          restart_dl_on_reset();
  extern virtual function void phase_ready_to_end(uvm_phase phase);
  extern protected virtual task          drain_dl(uvm_phase phase);
  extern protected virtual function bit  is_dl_quiet();
  extern protected virtual function void check_dl_delivered(ualink_tl_link link, ualink_dl_env snd, ualink_dl_env rcv);
  extern virtual function void report_phase(uvm_phase phase);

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
    build_dl();
  end

endfunction: build_phase

// [dl] DL endpoints and the links between them
function void ualink_upli_basic_env::build_dl();
  int unsigned rate = 0, delay = 2;

  tl_link_a2b.use_dl = 1;
  tl_link_b2a.use_dl = 1;
  dl_a2b_imp = new("dl_a2b_imp", this);
  dl_b2a_imp = new("dl_b2a_imp", this);

  dl_cfg            = ualink_dl_config::type_id::create("dl_cfg");
  dl_cfg.llr_enable = 1;
  dl_a     = ualink_dl_env::type_id::create("dl_a", this);
  dl_b     = ualink_dl_env::type_id::create("dl_b", this);
  dl_a.cfg = dl_cfg;
  dl_b.cfg = dl_cfg;

  pl_a2b = ualink_dl_tb_cw_link::type_id::create("pl_a2b", this);
  pl_b2a = ualink_dl_tb_cw_link::type_id::create("pl_b2a", this);
  void'($value$plusargs("DL_CORRUPT_FLIT=%d", pl_a2b.corrupt_nth));
  void'($value$plusargs("DL_CORRUPT_RATE=%d", rate));
  void'($value$plusargs("DL_DELAY=%d", delay));
  pl_a2b.corrupt_rate = rate;
  pl_b2a.corrupt_rate = rate;
  pl_a2b.delay_slots  = delay;
  pl_b2a.delay_slots  = delay;

  // [dl-log]
  dl_log_a2b = make_dl_log("dl_log_a2b", "DL-A", "DL-B", "dl_A2B.log");
  dl_log_b2a = make_dl_log("dl_log_b2a", "DL-B", "DL-A", "dl_B2A.log");
endfunction: build_dl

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
    connect_dl();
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

// [dl] TL links <-> DL endpoints <-> links in place of the PL
function void ualink_upli_basic_env::connect_dl();
  // A to B
  tl_link_a2b.to_dl_ap.connect(dl_a.tl_tx_export);
  dl_a.dl_tx_ap.connect(pl_a2b.analysis_export);
  pl_a2b.out_ap.connect(dl_b.dl_rx_export);
  dl_b.tl_rx_ap.connect(dl_a2b_imp);
  // B to A
  tl_link_b2a.to_dl_ap.connect(dl_b.tl_tx_export);
  dl_b.dl_tx_ap.connect(pl_b2a.analysis_export);
  pl_b2a.out_ap.connect(dl_a.dl_rx_export);
  dl_a.tl_rx_ap.connect(dl_b2a_imp);
  pl_a2b.rs_ap.connect(dl_b.rs_ind_export);
  pl_b2a.rs_ap.connect(dl_a.rs_ind_export);
  // [dl-log]
  dl_a.tx_agent.dl_ap.connect(dl_log_a2b.sent_imp);
  pl_a2b.out_ap.connect(dl_log_a2b.arrived_imp);
  dl_b.rx_agent.rx_ctrl.good_ap.connect(dl_log_a2b.accepted_imp);
  dl_a.link_status_ap.connect(dl_log_a2b.snd_state_imp);
  dl_b.link_status_ap.connect(dl_log_a2b.rcv_state_imp);
  dl_b.tx_agent.dl_ap.connect(dl_log_b2a.sent_imp);
  pl_b2a.out_ap.connect(dl_log_b2a.arrived_imp);
  dl_a.rx_agent.rx_ctrl.good_ap.connect(dl_log_b2a.accepted_imp);
  dl_b.link_status_ap.connect(dl_log_b2a.snd_state_imp);
  dl_a.link_status_ap.connect(dl_log_b2a.rcv_state_imp);
endfunction: connect_dl

// [dl] FLITs that come out of the DL. The link gives them to the TL, one per clock.
function void ualink_upli_basic_env::write_dl_a2b(ualink_dl_tl_flit f);
  tl_link_a2b.from_dl(f.data, f.msg, f.err);
endfunction: write_dl_a2b

function void ualink_upli_basic_env::write_dl_b2a(ualink_dl_tl_flit f);
  tl_link_b2a.from_dl(f.data, f.msg, f.err);
endfunction: write_dl_b2a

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
  if (!tl_passthrough) restart_dl_on_reset();
endtask: run_phase

// [dl] A UPLI reset also restarts the TLs and the links, so both DL ends restart with
// them. A and B have the same reset in ualink_upli_top.
task ualink_upli_basic_env::restart_dl_on_reset();
  wait (tl_cfg.upli_vif.upli_resetn === 1'b1);
  forever begin
    @(negedge tl_cfg.upli_vif.upli_resetn);
    dl_a.reinit();
    dl_b.reinit();
    pl_a2b.restart();
    pl_b2a.restart();
    dl_log_a2b.restart();     // [dl-log]
    dl_log_b2a.restart();
  end
endtask: restart_dl_on_reset

// [dl] A UPLI test ends with its last response. The last FLITs, usually credits,
// may still be on the way or wait for a replay or an Ack then. This keeps the run phase
// open until everything has arrived, for 20 us at most; check_phase reports the rest.
function void ualink_upli_basic_env::phase_ready_to_end(uvm_phase phase);
  super.phase_ready_to_end(phase);
  if (phase.get_name() != "run" || tl_passthrough || m_drain_done || is_dl_quiet()) return;
  phase.raise_objection(this, "DL traffic");
  fork
    drain_dl(phase);
  join_none
endfunction: phase_ready_to_end

task ualink_upli_basic_env::drain_dl(uvm_phase phase);
  int unsigned quiet = 0;
  for (int i = 0; i < 2000 && quiet < 5; i++) begin
    #10ns;
    quiet = is_dl_quiet() ? quiet + 1 : 0;
  end
  if (quiet < 5) m_drain_done = 1;
  phase.drop_objection(this, "DL traffic");
endtask: drain_dl

function bit ualink_upli_basic_env::is_dl_quiet();
  return dl_a.is_idle() && dl_b.is_idle() && pl_a2b.n_payload() == 0 && pl_b2a.n_payload() == 0 &&
         tl_link_a2b.is_empty() && tl_link_b2a.is_empty();
endfunction: is_dl_quiet

// no packet may be half received and all TL credits must be accounted for
function void ualink_upli_basic_env::check_phase(uvm_phase phase);
  super.check_phase(phase);
  if (tl_passthrough) return;
  tl_link_a2b.check_direction(tl_env.tl_core,   tl_env_b.tl_core, tl_link_b2a);
  tl_link_b2a.check_direction(tl_env_b.tl_core, tl_env.tl_core,   tl_link_a2b);
  check_dl_delivered(tl_link_a2b, dl_a, dl_b);
  check_dl_delivered(tl_link_b2a, dl_b, dl_a);
endfunction: check_phase

// [dl] with both DL ends idle no FLIT may be missing
function void ualink_upli_basic_env::check_dl_delivered(ualink_tl_link link, ualink_dl_env snd, ualink_dl_env rcv);
  if (snd.is_idle() && rcv.is_idle() && link.num_in_dl() != 0)
    `uvm_error("TL_DL", $sformatf("%0d FLIT(s) of %s were not delivered by the DL", link.num_in_dl(), link.get_name()))
endfunction: check_dl_delivered

function void ualink_upli_basic_env::report_phase(uvm_phase phase);
  super.report_phase(phase);
  if (tl_passthrough) return;
  // "make regress" looks for these lines
  `uvm_info("TL_DL", $sformatf("FLITs through the DL: %0d (%0d A to B, %0d B to A)",
                               tl_link_a2b.n_through_dl + tl_link_b2a.n_through_dl,
                               tl_link_a2b.n_through_dl, tl_link_b2a.n_through_dl), UVM_LOW)
  `uvm_info("TL_DL", $sformatf("DL replay: %0d DL Flits corrupted, %0d replays", pl_a2b.n_corrupted + pl_b2a.n_corrupted,
                               dl_a.tx_agent.tx_ctrl.n_replays + dl_b.tx_agent.tx_ctrl.n_replays), UVM_LOW)
endfunction: report_phase

`endif // UALINK_upli_basic_env_SV
