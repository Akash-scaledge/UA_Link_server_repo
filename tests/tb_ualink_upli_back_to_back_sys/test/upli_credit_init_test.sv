`ifndef UPLI_CREDIT_INIT_TEST_SV
`define UPLI_CREDIT_INIT_TEST_SV

// ----------------------------------------------------------------------------
// [credit-init] upli_credit_init_checker : passive check of one link against the
//   credit rules of spec 2.6. It only looks at the link's signals, not at the
//   agents, so it does not depend on the logic it checks. For each channel
//   (Request, OrigData, WrRsp, RdRsp) and each port:
//     1. no beat before *CreditInitDone was high for 2 clocks in a row
//     2. a returned credit carries the Pool bit and VC of a beat that used one
//     3. at the end, every Pool/VC combination got back as many credits as its
//        beats used, and every channel carried at least one beat
//     4. [spec-fix] a beat has a credit of the kind it names: a Pool credit
//        (*Pool = 1) or a VC credit of its own VC (*Pool = 0)
// ----------------------------------------------------------------------------
class upli_credit_init_checker extends uvm_component;

  `uvm_component_utils(upli_credit_init_checker)

  virtual ualink_upli_orignator_interface vif;   // sees all four channels of the link
  string link_name = "?";

  string       ch_name[4];
  int unsigned high_cnt[4][4];      // [channel][port] clocks in a row InitDone was high
  bit [3:0]    complete[4];         // [channel][port] initial credit release complete
  realtime     complete_t[4];       // port 0: when it completed
  realtime     first_t[4];          // first beat of the channel
  int unsigned beats[4];
  int unsigned early[4];            // beats that broke rule 1
  int unsigned used[4][4][8];       // [channel][port][{pool, vc}] credits used by beats
  int unsigned ret[4][4][8];        // [channel][port][{pool, vc}] credits given back
  int          left[4][4][5];       // [spec-fix] [channel][port][0..3 = VC credits of VC, 4 = Pool] sender's credits

  function new(string name = "upli_credit_init_checker", uvm_component parent = null);
    super.new(name, parent);
    ch_name[0] = "Request";
    ch_name[1] = "OrigData";
    ch_name[2] = "WrRsp";
    ch_name[3] = "RdRsp";
  endfunction

  protected function string kind_s(int k);
    if (k >= 4) return $sformatf("Pool VC %0d", k - 4);
    return $sformatf("VC credit VC %0d", k);
  endfunction

  // one clock of one channel. crd_vc / crd_num: 2 bits per port, port 0 lowest.
  protected function void sample(int c, bit vld, bit [1:0] port, bit pool, bit [1:0] vc,
                                 bit [3:0] init_done, bit [3:0] crd_vld, bit [3:0] crd_pool,
                                 bit [7:0] crd_vc, bit [7:0] crd_num);
    int k;
    if (vld) begin
      if (beats[c] == 0) first_t[c] = $realtime;
      beats[c] = beats[c] + 1;
      k = {pool, vc};
      used[c][port][k] = used[c][port][k] + 1;
      // [spec-fix] rule 4. A credit seen in this clock is counted below, after the beat.
      left[c][port][pool ? 4 : vc] = left[c][port][pool ? 4 : vc] - 1;
      if (left[c][port][pool ? 4 : vc] < 0)
        `uvm_error("UPLI_CREDIT_INIT", $sformatf("Link %s: %s beat on port %0d VC %0d at %0t with *Pool = %0b, but the sender has no %s credit left (spec 2.6)",
                   link_name, ch_name[c], port, vc, $time, pool, pool ? "Pool" : "VC"))
      if (!complete[c][port]) begin
        early[c] = early[c] + 1;
        if (early[c] == 1)   // the rest is counted in report_phase
          `uvm_error("UPLI_CREDIT_INIT", $sformatf("Link %s: %s beat on port %0d at %0t, but %sCreditInitDone[%0d] was not yet high for 2 clocks (spec 2.6)",
                     link_name, ch_name[c], port, $time, (c == 0) ? "Req" : ch_name[c], port))
      end
    end
    for (int p = 0; p < 4; p++) begin
      if (crd_vld[p]) begin   // [spec-fix]
        k = crd_pool[p] ? 4 : crd_vc[2*p +: 2];
        left[c][p][k] = left[c][p][k] + crd_num[2*p +: 2] + 1;
      end
      if (crd_vld[p] && init_done[p]) begin   // after the initial release: a credit return
        k = {crd_pool[p], crd_vc[2*p +: 2]};
        ret[c][p][k] = ret[c][p][k] + crd_num[2*p +: 2] + 1;
        if (ret[c][p][k] > used[c][p][k])
          `uvm_error("UPLI_CREDIT_INIT", $sformatf("Link %s: %s port %0d at %0t: %0d credit(s) returned as %s, but only %0d beat(s) used one",
                     link_name, ch_name[c], p, $time, ret[c][p][k], kind_s(k), used[c][p][k]))
      end
      if (!complete[c][p]) begin
        high_cnt[c][p] = init_done[p] ? high_cnt[c][p] + 1 : 0;
        if (high_cnt[c][p] >= 2) begin
          complete[c][p] = 1'b1;
          if (p == 0) complete_t[c] = $realtime;
        end
      end
    end
  endfunction

  virtual task run_phase(uvm_phase phase);
    wait (vif.upli_resetn === 1'b1);
    forever begin
      @(vif.upli_orignator_mon_cb);
      sample(0, vif.upli_orignator_mon_cb.req_valid, vif.upli_orignator_mon_cb.req_port_id,
             vif.upli_orignator_mon_cb.req_pool, vif.upli_orignator_mon_cb.req_vc,
             vif.upli_orignator_mon_cb.req_credit_init_done, vif.upli_orignator_mon_cb.req_credit_vld,
             vif.upli_orignator_mon_cb.req_credit_pool,
             {vif.upli_orignator_mon_cb.req_credit_port3_vc, vif.upli_orignator_mon_cb.req_credit_port2_vc,
              vif.upli_orignator_mon_cb.req_credit_port1_vc, vif.upli_orignator_mon_cb.req_credit_port0_vc},
             {vif.upli_orignator_mon_cb.req_credit_port3_num, vif.upli_orignator_mon_cb.req_credit_port2_num,
              vif.upli_orignator_mon_cb.req_credit_port1_num, vif.upli_orignator_mon_cb.req_credit_port0_num});
      sample(1, vif.upli_orignator_mon_cb.orig_data_vld, vif.upli_orignator_mon_cb.orig_data_port_id,
             vif.upli_orignator_mon_cb.orig_data_pool, vif.upli_orignator_mon_cb.orig_data_vc,
             vif.upli_orignator_mon_cb.orig_data_credit_init_done, vif.upli_orignator_mon_cb.orig_data_credit_vld,
             vif.upli_orignator_mon_cb.orig_data_credit_pool,
             {vif.upli_orignator_mon_cb.orig_data_credit_port3_vc, vif.upli_orignator_mon_cb.orig_data_credit_port2_vc,
              vif.upli_orignator_mon_cb.orig_data_credit_port1_vc, vif.upli_orignator_mon_cb.orig_data_credit_port0_vc},
             {vif.upli_orignator_mon_cb.orig_data_credit_port3_num, vif.upli_orignator_mon_cb.orig_data_credit_port2_num,
              vif.upli_orignator_mon_cb.orig_data_credit_port1_num, vif.upli_orignator_mon_cb.orig_data_credit_port0_num});
      sample(2, vif.upli_orignator_mon_cb.wr_rsp_vld, vif.upli_orignator_mon_cb.wr_rsp_port_id,
             vif.upli_orignator_mon_cb.wr_rsp_pool, vif.upli_orignator_mon_cb.wr_rsp_vc,
             vif.upli_orignator_mon_cb.wr_rsp_credit_init_done, vif.upli_orignator_mon_cb.wr_rsp_credit_vld,
             vif.upli_orignator_mon_cb.wr_rsp_credit_pool,
             {vif.upli_orignator_mon_cb.wr_rsp_credit_port3_vc, vif.upli_orignator_mon_cb.wr_rsp_credit_port2_vc,
              vif.upli_orignator_mon_cb.wr_rsp_credit_port1_vc, vif.upli_orignator_mon_cb.wr_rsp_credit_port0_vc},
             {vif.upli_orignator_mon_cb.wr_rsp_credit_port3_num, vif.upli_orignator_mon_cb.wr_rsp_credit_port2_num,
              vif.upli_orignator_mon_cb.wr_rsp_credit_port1_num, vif.upli_orignator_mon_cb.wr_rsp_credit_port0_num});
      sample(3, vif.upli_orignator_mon_cb.rd_rsp_vld, vif.upli_orignator_mon_cb.rd_rsp_port_id,
             vif.upli_orignator_mon_cb.rd_rsp_pool, vif.upli_orignator_mon_cb.rd_rsp_vc,
             vif.upli_orignator_mon_cb.rd_rsp_credit_init_done, vif.upli_orignator_mon_cb.rd_rsp_credit_vld,
             vif.upli_orignator_mon_cb.rd_rsp_credit_pool,
             {vif.upli_orignator_mon_cb.rd_rsp_credit_port3_vc, vif.upli_orignator_mon_cb.rd_rsp_credit_port2_vc,
              vif.upli_orignator_mon_cb.rd_rsp_credit_port1_vc, vif.upli_orignator_mon_cb.rd_rsp_credit_port0_vc},
             {vif.upli_orignator_mon_cb.rd_rsp_credit_port3_num, vif.upli_orignator_mon_cb.rd_rsp_credit_port2_num,
              vif.upli_orignator_mon_cb.rd_rsp_credit_port1_num, vif.upli_orignator_mon_cb.rd_rsp_credit_port0_num});
    end
  endtask: run_phase

  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    for (int c = 0; c < 4; c++) begin
      if (beats[c] == 0)
        `uvm_error("UPLI_CREDIT_INIT", $sformatf("Link %s: no %s beat seen, so nothing was checked on this channel", link_name, ch_name[c]))
      for (int p = 0; p < 4; p++)
        for (int k = 0; k < 8; k++)
          if (ret[c][p][k] != used[c][p][k])
            `uvm_error("UPLI_CREDIT_INIT", $sformatf("Link %s: %s port %0d %s: %0d credit(s) used, %0d returned",
                       link_name, ch_name[c], p, kind_s(k), used[c][p][k], ret[c][p][k]))
    end
  endfunction: check_phase

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    for (int c = 0; c < 4; c++)
      `uvm_info("UPLI_CREDIT_INIT", $sformatf("Link %s %-8s: InitDone complete at %0t, first beat at %0t, %0d beat(s), %0d too early; Pool credits returned per VC 0..3: %0d %0d %0d %0d",
                link_name, ch_name[c], complete_t[c], first_t[c], beats[c], early[c],
                ret[c][0][4], ret[c][0][5], ret[c][0][6], ret[c][0][7]), UVM_LOW)
  endfunction: report_phase

endclass: upli_credit_init_checker

// ----------------------------------------------------------------------------
// [credit-init] upli_credit_init_test : no beat before *CreditInitDone, and Pool
//   credits come back with the VC of the beat (spec 2.6).
//   Traffic is that of upli_sb_rand_test (random Writes/Reads A -> B -> A, data
//   checked by the scoreboard) with a random VC per request. The requests are
//   queued right after reset, and each channel releases so many initial credits
//   that a beat is already waiting while they are still being released.
//   upli_credit_init_checker checks links A0 and B1.  PASS = UVM_ERROR : 0.
//
//   +NUM_TXNS=<n>     number of requests (default 64)
//   +NO_INIT_WAIT=1   self-test: the senders do not wait for *CreditInitDone.
//                     The run MUST then FAIL with UPLI_CREDIT_INIT errors.
// ----------------------------------------------------------------------------
class upli_credit_init_test extends upli_sb_rand_test;

  `uvm_component_utils(upli_credit_init_test)

  upli_credit_init_checker chk_a0;
  upli_credit_init_checker chk_b1;

  function new(string name = "upli_credit_init_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    int unsigned v;
    super.build_phase(phase);
    rand_vc = 1;

    // Up to 4 credits are released per clock, so n credits take n/4 clocks.
    // Link A0: A app originator <-> TL-A completer
    m_tl_cfg.comp_cfg[0].max_number_of_pool_request_cmd_credit[0] = 8;
    m_tl_cfg.comp_cfg[0].max_number_of_pool_orig_data_credit[0]   = 32;
    m_cfg.orig_cfg[0].max_number_of_pool_wr_rsp_credit[0]         = 512;
    m_cfg.orig_cfg[0].max_number_of_pool_rd_rsp_credit[0]         = 512;
    // Link B1: TL-B originator <-> B app completer (reached later, so more credits)
    m_cfg_b.comp_cfg[0].max_number_of_pool_request_cmd_credit[0]  = 128;
    m_cfg_b.comp_cfg[0].max_number_of_pool_orig_data_credit[0]    = 128;
    m_tl_cfg_b.orig_cfg[0].max_number_of_pool_wr_rsp_credit[0]    = 256;
    m_tl_cfg_b.orig_cfg[0].max_number_of_pool_rd_rsp_credit[0]    = 256;

    if ($value$plusargs("NO_INIT_WAIT=%d", v) && (v != 0)) begin
      `uvm_info("UPLI_CREDIT_INIT", "NO_INIT_WAIT=1: senders ignore *CreditInitDone; this run MUST FAIL with UPLI_CREDIT_INIT errors", UVM_NONE)
      m_cfg.orig_cfg[0].wait_credit_init_done      = 0;
      m_tl_cfg.comp_cfg[0].wait_credit_init_done   = 0;
      m_tl_cfg_b.orig_cfg[0].wait_credit_init_done = 0;
      m_cfg_b.comp_cfg[0].wait_credit_init_done    = 0;
    end

    chk_a0 = upli_credit_init_checker::type_id::create("chk_a0", this);
    chk_a0.link_name = "A0";
    chk_a0.vif       = m_cfg.upli_vif.get_orignator_if(0);
    chk_b1 = upli_credit_init_checker::type_id::create("chk_b1", this);
    chk_b1.link_name = "B1";
    chk_b1.vif       = m_cfg_b.upli_vif.get_orignator_if(1);
  endfunction

endclass: upli_credit_init_test

`endif // UPLI_CREDIT_INIT_TEST_SV
