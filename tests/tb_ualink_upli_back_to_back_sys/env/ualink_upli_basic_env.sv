`ifndef UALINK_upli_basic_env_SV
`define UALINK_upli_basic_env_SV

// ----------------------------------------------------------------------------
// ualink_upli_basic_env : builds the setup that ualink_system_config describes
//
//   acc[a].stn[s]    station s of accelerator a: application agents, TL, DLs
//   links[]          one per direction between two connected ports
//   sb[a]            scoreboard of the requests that accelerator a receives
//
// +DL_... and +TL_PASSTHROUGH plusargs: see ualink_system_config.apply_plusargs().
// ----------------------------------------------------------------------------
class ualink_upli_basic_env extends uvm_env;

  `uvm_component_utils(ualink_upli_basic_env)

  ualink_system_config   sys_cfg;         // from uvm_config_db "sys_cfg"

  ualink_device_env      acc[];
  ualink_port_link       links[$];
  // [upli-sb] write/read data integrity
  ualink_upli_scoreboard sb[];

  // Short names for accelerators 0 (A) and 1 (B), station 0, port 0. Valid from the end of
  // connect_phase. The DLs and links are null with +TL_PASSTHROUGH=1.
  ualink_upli_env        upli_env,    upli_env_b;
  ualink_tl_env          tl_env,      tl_env_b;
  ualink_dl_env          dl_a,        dl_b;
  ualink_tl_link         tl_link_a2b, tl_link_b2a;
  ualink_dl_tb_cw_link   pl_a2b,      pl_b2a;
  ualink_dl_flit_logger  dl_log_a2b,  dl_log_b2a;
  ualink_upli_scoreboard sb_a2b,      sb_b2a;       // A's requests to B, B's requests to A

  bit                    tl_passthrough = 0;        // copy of sys_cfg.tl_passthrough
  protected bit          m_drain_done;

  extern function new(string name = "ualink_upli_basic_env", uvm_component parent);
  extern virtual function void build_phase(uvm_phase phase);
  extern virtual function void connect_phase(uvm_phase phase);
  extern virtual task run_phase(uvm_phase phase);
  extern virtual function void phase_ready_to_end(uvm_phase phase);
  extern virtual function void check_phase(uvm_phase phase);
  extern virtual function void report_phase(uvm_phase phase);

  extern protected virtual function string           direction(int unsigned snd, int unsigned rcv, string to);
  extern protected virtual function ualink_port_link make_link(int unsigned snd, int unsigned rcv);
  extern protected virtual function void             connect_passthrough(ualink_station_env snd, ualink_station_env rcv);
  extern protected virtual function void             set_short_names();
  extern protected virtual task                      restart_dl_on_reset();
  extern protected virtual task                      drain_dl(uvm_phase phase);
  extern protected virtual function bit              is_dl_quiet();

endclass: ualink_upli_basic_env

function ualink_upli_basic_env::new(string name = "ualink_upli_basic_env", uvm_component parent);
  super.new(name, parent);
endfunction: new

// "A2B", "a2b" or "A->B"
function string ualink_upli_basic_env::direction(int unsigned snd, int unsigned rcv, string to);
  return {sys_cfg.acc_cfg[snd].label(), to, sys_cfg.acc_cfg[rcv].label()};
endfunction: direction

function void ualink_upli_basic_env::build_phase(uvm_phase phase);
  string problem;
  super.build_phase(phase);

  if (!uvm_config_db#(ualink_system_config)::get(this, "", "sys_cfg", sys_cfg))
    `uvm_fatal("SYS_CFG", "no ualink_system_config \"sys_cfg\" in uvm_config_db")
  problem = sys_cfg.validate();
  if (problem == "") begin
    sys_cfg.apply_plusargs();
    problem = sys_cfg.validate();
  end
  if (problem != "") `uvm_fatal("SYS_CFG", problem)
  `uvm_info("SYS_CFG", sys_cfg.convert2string(), UVM_LOW)
  tl_passthrough = sys_cfg.tl_passthrough;
  if (tl_passthrough)
    `uvm_info("TL_LINK", "TL_PASSTHROUGH=1: no FLITs, UPLI transactions go directly from TL to TL", UVM_LOW)

  acc = new[sys_cfg.acc_cfg.size()];
  sb  = new[acc.size()];
  foreach (acc[a]) begin
    int unsigned peer  = sys_cfg.direct_partner(a);
    string       to_me = direction(peer, a, "2");
    // Requests of a and the responses to them are in one log, upli_A2B.log
    acc[a]                = ualink_device_env::type_id::create($sformatf("acc_%0d", a), this);
    acc[a].cfg            = sys_cfg.acc_cfg[a];
    acc[a].tl_passthrough = tl_passthrough;
    acc[a].req_log_name   = {"upli_", direction(a, peer, "2"), ".log"};
    acc[a].tgt_log_name   = {"upli_", to_me, ".log"};

    // [upli-sb] the requests of peer to a: link 0 of peer, link 1 and the memory of a
    sb[a]               = ualink_upli_scoreboard::type_id::create({"sb_", to_me.tolower()}, this);
    sb[a].dir_name      = direction(peer, a, "->");
    sb[a].req_link_name = {sys_cfg.acc_cfg[peer].label(), "0"};
    sb[a].tgt_link_name = {sys_cfg.acc_cfg[a].label(), "1"};

    if (!tl_passthrough) links.push_back(make_link(a, peer));
  end
endfunction: build_phase

function ualink_port_link ualink_upli_basic_env::make_link(int unsigned snd, int unsigned rcv);
  string dir = direction(snd, rcv, "2");
  make_link            = ualink_port_link::type_id::create({"link_", dir.tolower()}, this);
  make_link.cfg        = sys_cfg.acc_cfg[snd].station_cfg[0].port_cfg[0];
  make_link.vif        = sys_cfg.acc_cfg[snd].station_cfg[0].tl_upli_cfg.upli_vif;
  make_link.snd_label  = sys_cfg.acc_cfg[snd].label();
  make_link.rcv_label  = sys_cfg.acc_cfg[rcv].label();
  make_link.dir        = dir.tolower();
  make_link.log_suffix = {dir, ".log"};
endfunction: make_link

function void ualink_upli_basic_env::connect_phase(uvm_phase phase);
  super.connect_phase(phase);
  foreach (acc[a]) begin
    int unsigned       peer = sys_cfg.direct_partner(a);
    ualink_station_env mine   = acc[a].stn[0];
    ualink_station_env theirs = acc[peer].stn[0];
    if (tl_passthrough) connect_passthrough(mine, theirs);
    else                links[a].connect_ports(mine.tl_env.tl_core, mine.dl[0], theirs.tl_env.tl_core, theirs.dl[0]);
    // [upli-sb] requester side from the app originator monitor, target side from the peer
    //           app completer monitor; target memory for checks
    theirs.upli_env.upli_orignator_agent[0].orig_monitor.orig_mon_ap.connect(sb[a].req_export);
    mine.upli_env.upli_completer_agent[0].comp_monitor.comp_mon_ap.connect(sb[a].tgt_export);
    sb[a].tgt_cfg = mine.cfg.app_cfg.comp_cfg[0];
  end
  set_short_names();
endfunction: connect_phase

// What the TL of snd receives on UPLI goes to the TL of rcv
function void ualink_upli_basic_env::connect_passthrough(ualink_station_env snd, ualink_station_env rcv);
  snd.tl_env.tl_rx_agent.comp_driver.req_out_ap.connect(rcv.req_fifo.analysis_export);
  snd.tl_env.tl_tx_agent.orig_driver.rsp_out_ap.connect(rcv.rsp_fifo.analysis_export);
endfunction: connect_passthrough

function void ualink_upli_basic_env::set_short_names();
  upli_env   = acc[0].stn[0].upli_env;
  tl_env     = acc[0].stn[0].tl_env;
  upli_env_b = acc[1].stn[0].upli_env;
  tl_env_b   = acc[1].stn[0].tl_env;
  sb_a2b     = sb[1];
  sb_b2a     = sb[0];
  if (tl_passthrough) return;
  dl_a        = acc[0].stn[0].dl[0];
  dl_b        = acc[1].stn[0].dl[0];
  tl_link_a2b = links[0].tl_link;
  tl_link_b2a = links[1].tl_link;
  pl_a2b      = links[0].pl;
  pl_b2a      = links[1].pl;
  dl_log_a2b  = links[0].dl_log;
  dl_log_b2a  = links[1].dl_log;
endfunction: set_short_names

task ualink_upli_basic_env::run_phase(uvm_phase phase);
  if (!tl_passthrough) restart_dl_on_reset();
endtask: run_phase

// [dl] A UPLI reset also restarts the TLs and the links, so both DL ends restart with
// them. All interfaces have the same reset in ualink_upli_top.
task ualink_upli_basic_env::restart_dl_on_reset();
  virtual ualink_upli_interface vif = sys_cfg.acc_cfg[0].station_cfg[0].tl_upli_cfg.upli_vif;
  wait (vif.upli_resetn === 1'b1);
  forever begin
    @(negedge vif.upli_resetn);
    foreach (acc[a]) acc[a].stn[0].dl[0].reinit();
    foreach (links[i]) links[i].restart();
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
  foreach (links[i]) if (!links[i].is_quiet()) return 0;
  return 1;
endfunction: is_dl_quiet

function void ualink_upli_basic_env::check_phase(uvm_phase phase);
  super.check_phase(phase);
  // a link and its opposite direction are neighbours in links[]
  foreach (links[i]) links[i].check_link(links[i ^ 1]);
endfunction: check_phase

function void ualink_upli_basic_env::report_phase(uvm_phase phase);
  int unsigned n_flits, n_corrupted, n_replays;
  string       per_link;
  super.report_phase(phase);
  if (tl_passthrough) return;
  foreach (links[i]) begin
    n_flits     += links[i].tl_link.n_through_dl;
    n_corrupted += links[i].pl.n_corrupted;
    per_link     = {per_link, (i == 0) ? "" : ", ",
                    $sformatf("%0d %s to %s", links[i].tl_link.n_through_dl, links[i].snd_label, links[i].rcv_label)};
  end
  foreach (acc[a]) n_replays += acc[a].stn[0].dl[0].tx_agent.tx_ctrl.n_replays;
  // "make regress" looks for these lines
  `uvm_info("TL_DL", $sformatf("FLITs through the DL: %0d (%s)", n_flits, per_link), UVM_LOW)
  `uvm_info("TL_DL", $sformatf("DL replay: %0d DL Flits corrupted, %0d replays", n_corrupted, n_replays), UVM_LOW)
endfunction: report_phase

`endif // UALINK_upli_basic_env_SV
