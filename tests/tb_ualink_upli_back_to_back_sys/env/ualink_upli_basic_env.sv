`ifndef UALINK_upli_basic_env_SV
`define UALINK_upli_basic_env_SV

// ----------------------------------------------------------------------------
// ualink_upli_basic_env : builds the setup that ualink_system_config describes
//
//   acc[a].stn[s]    station s of accelerator a: application agents, TL, one DL per port
//   links[]          one per direction between two connected ports, see link_of()
//   sb[a][s]         scoreboard of the requests that accelerator a receives on station s
//
// Direct topology: port p of station s is connected to port p of station s of the partner.
//
// +DL_... and +TL_PASSTHROUGH plusargs: see ualink_system_config.apply_plusargs().
// ----------------------------------------------------------------------------
class ualink_upli_basic_env extends uvm_env;

  `uvm_component_utils(ualink_upli_basic_env)

  ualink_system_config   sys_cfg;         // from uvm_config_db "sys_cfg"

  ualink_device_env      acc[];
  ualink_port_link       links[$];
  // [upli-sb] write/read data integrity
  ualink_upli_scoreboard sb[][];
  ualink_system_coverage cov;             // [cov] setup and directions; the links: acc[a].stn[s].cov_app, cov_tl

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

  // The link on which accelerator a sends from port p of station s
  extern virtual function ualink_port_link link_of(int unsigned a, int unsigned s, int unsigned p);

  extern protected virtual function ualink_port_link make_link(int unsigned a, int unsigned s, int unsigned p);
  extern protected virtual function void             make_scoreboards(int unsigned a);
  extern protected virtual function void             connect_passthrough(ualink_station_env snd, ualink_station_env rcv);
  extern protected virtual function void             set_short_names();
  extern protected virtual task                      restart_dl_on_reset();
  extern protected virtual task                      drain_dl(uvm_phase phase);
  extern protected virtual function bit              is_dl_quiet();

endclass: ualink_upli_basic_env

function ualink_upli_basic_env::new(string name = "ualink_upli_basic_env", uvm_component parent);
  super.new(name, parent);
endfunction: new

// links[] holds port by port, and for each port accelerator 0 and then 1. So a link and its
// opposite direction are neighbours.
function ualink_port_link ualink_upli_basic_env::link_of(int unsigned a, int unsigned s, int unsigned p);
  return links[acc.size() * (s * sys_cfg.num_ports() + p) + a];
endfunction: link_of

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
  sys_cfg.finish();
  `uvm_info("SYS_CFG", sys_cfg.convert2string(), UVM_LOW)
  tl_passthrough = sys_cfg.tl_passthrough;
  if (tl_passthrough)
    `uvm_info("TL_LINK", "TL_PASSTHROUGH=1: no FLITs, UPLI transactions go directly from TL to TL", UVM_LOW)

  acc = new[sys_cfg.acc_cfg.size()];
  sb  = new[acc.size()];
  foreach (acc[a]) begin
    acc[a]                = ualink_device_env::type_id::create($sformatf("acc_%0d", a), this);
    acc[a].cfg            = sys_cfg.acc_cfg[a];
    acc[a].tl_passthrough = tl_passthrough;
    acc[a].file_label     = sys_cfg.acc_cfg[a].file_label();
    make_scoreboards(a);
  end
  cov         = ualink_system_coverage::type_id::create("cov", this);
  cov.sys_cfg = sys_cfg;
  cov.acc     = acc;
  if (!tl_passthrough)
    for (int s = 0; s < sys_cfg.num_stations; s++)
      for (int p = 0; p < sys_cfg.num_ports(); p++)
        foreach (acc[a]) links.push_back(make_link(a, s, p));
endfunction: build_phase

// [upli-sb] The requests of the partner to a: link 0 of the partner, link 1 and the memory of
// a. One scoreboard per station; together they check that a 256-byte region stays on one port.
function void ualink_upli_basic_env::make_scoreboards(int unsigned a);
  ualink_device_config   me      = sys_cfg.acc_cfg[a];
  ualink_device_config   from    = sys_cfg.acc_cfg[sys_cfg.direct_partner(a)];
  ualink_upli_region_map regions = new();
  sb[a] = new[sys_cfg.num_stations];
  foreach (sb[a][s]) begin
    sb[a][s]               = ualink_upli_scoreboard::type_id::create($sformatf("sb_from_%s_s%0d", from.file_label(), s), this);
    sb[a][s].dir_name      = $sformatf("%s->%s s%0d", from.label(), me.label(), s);
    sb[a][s].req_link_name = {from.label(), "0"};
    sb[a][s].tgt_link_name = {me.label(), "1"};
    sb[a][s].station       = s;
    sb[a][s].req_acc_id    = from.acc_id;
    sb[a][s].tgt_acc_id    = me.acc_id;
    sb[a][s].regions       = regions;
  end
endfunction: make_scoreboards

function ualink_port_link ualink_upli_basic_env::make_link(int unsigned a, int unsigned s, int unsigned p);
  ualink_device_config me   = sys_cfg.acc_cfg[a];
  string               from = $sformatf("from_%s_s%0dp%0d", me.file_label(), s, p);
  make_link           = ualink_port_link::type_id::create({"link_", from}, this);
  make_link.cfg       = me.station_cfg[s].port_cfg[p];
  make_link.vif       = me.station_cfg[s].tl_upli_cfg.upli_vif;
  make_link.snd_label = me.label();
  make_link.rcv_label = sys_cfg.acc_cfg[sys_cfg.direct_partner(a)].label();
  make_link.from      = from;
endfunction: make_link

function void ualink_upli_basic_env::connect_phase(uvm_phase phase);
  super.connect_phase(phase);
  foreach (acc[a]) foreach (acc[a].stn[s]) begin
    ualink_station_env mine   = acc[a].stn[s];
    ualink_station_env theirs = acc[sys_cfg.direct_partner(a)].stn[s];
    if (tl_passthrough) connect_passthrough(mine, theirs);
    else
      foreach (mine.dl[p])
        link_of(a, s, p).connect_ports(mine.tl_env.port_core[p], mine.dl[p], theirs.tl_env.port_core[p], theirs.dl[p]);
    // [upli-sb] requester side from the app originator monitor, target side from the peer
    //           app completer monitor; target memory for checks
    theirs.upli_env.upli_orignator_agent[0].orig_monitor.orig_mon_ap.connect(sb[a][s].req_export);
    mine.upli_env.upli_completer_agent[0].comp_monitor.comp_mon_ap.connect(sb[a][s].tgt_export);
    sb[a][s].tgt_cfg = mine.cfg.app_cfg.comp_cfg[0];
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
  sb_a2b     = sb[1][0];
  sb_b2a     = sb[0][0];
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
    foreach (acc[a]) foreach (acc[a].stn[s]) foreach (acc[a].stn[s].dl[p]) acc[a].stn[s].dl[p].reinit();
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
  int unsigned from[] = new[acc.size()];
  string       per_acc;
  super.report_phase(phase);
  if (tl_passthrough) return;
  foreach (links[i]) begin
    n_flits     += links[i].tl_link.n_through_dl;
    n_corrupted += links[i].pl.n_corrupted;
    from[i % acc.size()] += links[i].tl_link.n_through_dl;
  end
  foreach (acc[a]) begin
    per_acc = {per_acc, (a == 0) ? "" : ", ", $sformatf("%0d %s to %s", from[a], sys_cfg.acc_cfg[a].label(),
                                                       sys_cfg.acc_cfg[sys_cfg.direct_partner(a)].label())};
    foreach (acc[a].stn[s]) foreach (acc[a].stn[s].dl[p]) n_replays += acc[a].stn[s].dl[p].tx_agent.tx_ctrl.n_replays;
  end
  // "make regress" looks for these lines
  `uvm_info("TL_DL", $sformatf("FLITs through the DL: %0d (%s)", n_flits, per_acc), UVM_LOW)
  if (links.size() > acc.size())
    foreach (links[i])
      `uvm_info("TL_DL", $sformatf("  %s: %0d FLITs", links[i].from, links[i].tl_link.n_through_dl), UVM_LOW)
  `uvm_info("TL_DL", $sformatf("DL replay: %0d DL Flits corrupted, %0d replays", n_corrupted, n_replays), UVM_LOW)
endfunction: report_phase

`endif // UALINK_upli_basic_env_SV
