`ifndef UALINK_MULTI_PORT_TEST_SV
`define UALINK_MULTI_PORT_TEST_SV

// ----------------------------------------------------------------------------
// [ports] ualink_multi_port_test : traffic on every port of both accelerators at once
//   Default setup: 2 accelerators (ID 0x00A and 0x00B), 2 stations x 4 ports = 8 ports each.
//   On every port, NUM_TXNS (default 32) random Writes and Reads go to the partner, all
//   started at the same time. The ports share one address window, 256 bytes in turn, as
//   ualink_system_config.route() says. All stations of an accelerator use its one memory.
//
//   Checks here:
//     - every Request is answered, and each port carried its NUM_TXNS Requests and FLITs
//     - with 2 or 4 ports per station, the bursts of different ports overlapped on UPLI
//   The scoreboards check data, accelerator IDs and the port of each 256-byte region, the
//   TDM checkers the turns of the ports, and the env the TL credits of every port.
//   PASS = UVM_ERROR : 0
//
//   +NUM_TXNS=<n>  Requests per port (default 32, at most 2000)
//   +NUM_STATIONS=<n>  +NUM_PORTS=<1|2|4>  another setup, see ualink_upli_base_test
//   +WRONG_PORT=1  self-test: A's port 1 of station 0 uses the regions of port 0.
//                  The run MUST then FAIL with UPLI_SB errors "PORT OF REGION".
// ----------------------------------------------------------------------------
class ualink_multi_port_test extends ualink_upli_base_test;

  `uvm_component_utils(ualink_multi_port_test)

  localparam bit [63:0] BASE_ADDR = 64'h0000_4000_0000;

  int unsigned num_txns   = 32;
  bit          wrong_port = 0;

  uvm_tlm_analysis_fifo #(ualink_upli_orignator_transaction) rsp[][];   // [accelerator][station]
  int unsigned n_rsp;

  function new(string name = "ualink_multi_port_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    void'($value$plusargs("NUM_TXNS=%d", num_txns));
    if (num_txns < 1)    num_txns = 1;
    if (num_txns > 2000) num_txns = 2000;   // keep tags unique per port
    wrong_port = $test$plusargs("WRONG_PORT=1");
    rsp = new[m_sys_cfg.num_accelerators];
    foreach (rsp[a]) begin
      rsp[a] = new[m_sys_cfg.num_stations];
      foreach (rsp[a][s]) begin
        rsp[a][s] = new($sformatf("rsp_%0d_%0d", a, s), this);
        m_sys_cfg.acc_cfg[a].station_cfg[s].set_traffic(4, 8, 4, 8);
      end
    end
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    foreach (rsp[a]) foreach (rsp[a][s])
      m_env.acc[a].stn[s].upli_env.upli_orignator_agent[0].orig_driver.rsp_out_ap.connect(rsp[a][s].analysis_export);
  endfunction

  // Random traffic of accelerator a on port p of station s
  virtual task send(int unsigned a, int unsigned s, int unsigned p);
    int unsigned     n_all = m_sys_cfg.num_stations * m_sys_cfg.num_ports();
    int unsigned     index = s * m_sys_cfg.num_ports() + p;
    int unsigned     stn;
    bit [1:0]        port;
    upli_sb_rand_seq seq   = upli_sb_rand_seq::type_id::create($sformatf("seq_%0d_%0d_%0d", a, s, p));
    if (wrong_port && a == 0 && index == 1) index = 0;
    seq.num_txns      = num_txns;
    seq.port_id       = p;
    seq.base_addr     = BASE_ADDR + 256 * index;
    seq.region_stride = 256 * n_all;
    m_sys_cfg.route(seq.base_addr, stn, port);
    if (!wrong_port && (stn != s || port != p))
      `uvm_error("MULTI_PORT", $sformatf("route() gives station %0d port %0d for the window of station %0d port %0d", stn, port, s, p))
    seq.start(m_env.acc[a].stn[s].upli_env.upli_orignator_agent[0].orig_sequencer);
  endtask

  virtual task count_rsps(int unsigned a, int unsigned s);
    ualink_upli_orignator_transaction r;
    forever begin
      rsp[a][s].get(r);
      n_rsp++;
    end
  endtask

  virtual task run_phase(uvm_phase phase);
    int unsigned n_all  = m_sys_cfg.num_accelerators * m_sys_cfg.num_stations * m_sys_cfg.num_ports() * num_txns;
    int unsigned waited = 0;

    phase.raise_objection(this);
    wait (m_cfg.upli_vif.upli_resetn === 1'b1);
    foreach (rsp[a]) foreach (rsp[a][s]) begin
      automatic int unsigned acc = a, stn = s;
      fork
        count_rsps(acc, stn);
      join_none
      for (int p = 0; p < m_sys_cfg.num_ports(); p++) begin
        automatic int unsigned port = p;
        fork
          send(acc, stn, port);
        join_none
      end
    end
    while (n_rsp < n_all && waited < 200 + 10 * num_txns) begin
      #100ns;
      waited++;
    end
    if (n_rsp != n_all)
      `uvm_error("MULTI_PORT", $sformatf("%0d of %0d Requests were answered", n_rsp, n_all))
    else
      `uvm_info("MULTI_PORT", $sformatf("all %0d Requests were answered at %0t", n_all, $time), UVM_LOW)
    #100ns;
    phase.drop_objection(this);
  endtask

  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    foreach (rsp[a]) foreach (rsp[a][s]) begin
      ualink_station_env stn = m_env.acc[a].stn[s];
      string             who = $sformatf("accelerator 0x%03h station %0d", m_sys_cfg.acc_id[a], s);
      for (int p = 0; p < m_sys_cfg.num_ports(); p++) begin
        if (stn.tdm_app.n_req[p] != num_txns)
          `uvm_error("MULTI_PORT", $sformatf("%s port %0d sent %0d Requests, expected %0d", who, p, stn.tdm_app.n_req[p], num_txns))
        if (!m_env.tl_passthrough && m_env.link_of(a, s, p).tl_link.n_through_dl == 0)
          `uvm_error("MULTI_PORT", $sformatf("no FLIT left %s port %0d", who, p))
      end
      if (m_sys_cfg.num_ports() > 1 && num_txns >= 16 && (stn.tdm_app.n_overlap == 0 || stn.tdm_tl.n_overlap == 0))
        `uvm_error("MULTI_PORT", $sformatf("%s: the bursts of its ports never overlapped", who))
      if (stn.cfg.app_cfg.comp_cfg[0].mem != m_sys_cfg.mem[m_sys_cfg.acc_id[a]])
        `uvm_error("MULTI_PORT", $sformatf("%s does not use the memory of its accelerator", who))
      `uvm_info("MULTI_PORT", $sformatf("%s: %0d Requests to 0x%03h, %0d overlapping beats on link %s", who,
                stn.tdm_app.n_req.sum(), m_sys_cfg.acc_id[m_sys_cfg.direct_partner(a)], stn.tdm_app.n_overlap, stn.tdm_app.link_name), UVM_LOW)
    end
    foreach (m_sys_cfg.acc_id[a])
      `uvm_info("MULTI_PORT", $sformatf("memory of accelerator 0x%03h: %s", m_sys_cfg.acc_id[a],
                m_sys_cfg.mem[m_sys_cfg.acc_id[a]].convert2string()), UVM_LOW)
  endfunction

endclass: ualink_multi_port_test

`endif // UALINK_MULTI_PORT_TEST_SV
