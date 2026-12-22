`ifndef UPLI_PARITY_TEST_SV
`define UPLI_PARITY_TEST_SV

// ----------------------------------------------------------------------------
// [parity] upli_parity_catcher : takes the parity errors a test provoked on
//   purpose out of the UVM_ERROR count (they are printed as UVM_INFO) and keeps
//   their text, so the test can check that exactly the right error was reported.
//   UPLI_SB errors are only taken out when they contain sb_text.
//   Anything else stays an error.
// ----------------------------------------------------------------------------
class upli_parity_catcher extends uvm_report_catcher;

  bit    enable;            // 0 = catch nothing
  string sb_text = "";      // expected scoreboard message, "" = none
  string msgs[$];           // UPLI_PARITY errors caught
  int unsigned n_sb;        // UPLI_SB errors caught

  function new(string name = "upli_parity_catcher");
    super.new(name);
  endfunction

  static function bit has(string s, string sub);
    if (sub.len() == 0 || s.len() < sub.len()) return 0;
    for (int i = 0; i <= s.len() - sub.len(); i++)
      if (s.substr(i, i + sub.len() - 1) == sub) return 1;
    return 0;
  endfunction

  virtual function action_e catch();
    if (enable && get_severity() == UVM_ERROR) begin
      if (get_id() == "UPLI_PARITY") begin
        msgs.push_back(get_message());
        set_severity(UVM_INFO);
        set_action(UVM_DISPLAY);
      end
      else if (get_id() == "UPLI_SB" && has(get_message(), sb_text)) begin
        n_sb++;
        set_severity(UVM_INFO);
        set_action(UVM_DISPLAY);
      end
    end
    return THROW;
  endfunction

endclass: upli_parity_catcher

// ----------------------------------------------------------------------------
// [parity] upli_parity_test : all 20 parity signals of the interface.
//   1. Clean traffic of upli_sb_rand_test (random Writes/Reads A -> B -> A, random
//      VCs, default 32): every receiver checks every parity signal, no error allowed.
//   2. For each parity signal: its sender inverts it once (cfg.parity_err_inj)
//      while A does one Write and one Read of 2 beats. Exactly one UPLI_PARITY
//      error must be reported, naming that signal and the agent receiving it.
//      Data and byte enable errors are put on beat 1: only beat 1 must then
//      travel on as poisoned (OrigDataError / RdRspDataError), with good parity.
//   All signals are tested on link A0, RdRspDataParity on B1 (so the poisoned
//   beat can be seen arriving at A). Receivers only report (parity_drop_mode = 0),
//   so the link stays usable; Drop Mode is tested by upli_parity_drop_test.
//   PASS = UVM_ERROR : 0 (the provoked errors are printed as UVM_INFO).
//
//   +NUM_TXNS=<n>   requests of step 1
// ----------------------------------------------------------------------------
class upli_parity_test extends upli_sb_rand_test;

  `uvm_component_utils(upli_parity_test)

  upli_parity_catcher catcher;
  uvm_tlm_analysis_fifo #(ualink_upli_completer_transaction) b_req_fifo;   // requests delivered to B's app

  ualink_upli_orignator_transaction rsp_q[$];   // responses delivered to A's app
  ualink_upli_completer_transaction breq_q[$];

  function new(string name = "upli_parity_test", uvm_component parent = null);
    super.new(name, parent);
    num_txns = 32;
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    rand_vc = 1;
    set_drop_mode(0);
    b_req_fifo = new("b_req_fifo", this);
    catcher = new("catcher");
    uvm_report_cb::add(null, catcher);
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    m_env.upli_env_b.upli_completer_agent[0].comp_driver.req_out_ap.connect(b_req_fifo.analysis_export);
  endfunction

  // the four agents on the path A -> B -> A
  virtual function void set_drop_mode(bit on);
    m_cfg.orig_cfg[0].parity_drop_mode      = on;
    m_tl_cfg.comp_cfg[0].parity_drop_mode   = on;
    m_tl_cfg_b.orig_cfg[0].parity_drop_mode = on;
    m_cfg_b.comp_cfg[0].parity_drop_mode    = on;
  endfunction

  // 1 = the originator drives this parity signal, 0 = the completer
  function bit driven_by_orig(upli_parity_e sig);
    return sig inside {UPLI_PAR_REQ_VLD, UPLI_PAR_REQ_ADDR, UPLI_PAR_REQ,
                       UPLI_PAR_ORIG_DATA_VLD, UPLI_PAR_ORIG_DATA, UPLI_PAR_ORIG_DATA_BYTE_EN,
                       UPLI_PAR_ORIG_DATA_FIELDS,
                       UPLI_PAR_WR_RSP_CREDIT_VLD, UPLI_PAR_WR_RSP_CREDIT,
                       UPLI_PAR_RD_RSP_CREDIT_VLD, UPLI_PAR_RD_RSP_CREDIT};
  endfunction

  // config of the agent that drives sig, and name of the agent that receives it
  function ualink_upli_config sender_cfg(upli_parity_e sig, output string receiver);
    if (sig == UPLI_PAR_RD_RSP_DATA) begin
      receiver = m_env.tl_env_b.tl_tx_agent.get_full_name();
      return m_cfg_b.comp_cfg[0];
    end
    if (driven_by_orig(sig)) begin
      receiver = m_env.tl_env.tl_rx_agent.get_full_name();
      return m_cfg.orig_cfg[0];
    end
    receiver = m_env.upli_env.upli_orignator_agent[0].get_full_name();
    return m_tl_cfg.comp_cfg[0];
  endfunction

  // One 2-beat Write and one 2-beat Read; collects what A and B get within t.
  virtual task write_and_read(time t);
    upli_mem_wr_seq wr;
    upli_mem_rd_seq rd;
    ualink_upli_orignator_transaction r;
    ualink_upli_completer_transaction q;
    rsp_q.delete();
    breq_q.delete();
    wr = upli_mem_wr_seq::type_id::create("wr");
    wr.addr = 64'h4000_0000; wr.num_beats = 2;
    rd = upli_mem_rd_seq::type_id::create("rd");
    rd.addr = 64'h4000_0000; rd.num_beats = 2;
    wr.start(m_env.upli_env.upli_orignator_agent[0].orig_sequencer);
    rd.start(m_env.upli_env.upli_orignator_agent[0].orig_sequencer);
    #(t);
    while (a_rsp_fifo.try_get(r)) rsp_q.push_back(r);
    while (b_req_fifo.try_get(q)) breq_q.push_back(q);
  endtask

  // exactly one parity error, for this signal, at this receiver
  function void check_report(upli_parity_e sig, string receiver);
    string sname = ualink_upli_common::parity_name(sig);
    if (catcher.msgs.size() != 1)
      `uvm_error("UPLI_PARITY_TEST", $sformatf("%s inverted once: %0d parity error(s) reported, expected 1", sname, catcher.msgs.size()))
    foreach (catcher.msgs[i])
      if (!upli_parity_catcher::has(catcher.msgs[i], {": ", sname, " error"}) ||
          !upli_parity_catcher::has(catcher.msgs[i], receiver))
        `uvm_error("UPLI_PARITY_TEST", $sformatf("%s inverted: expected an error on it from %s, got: %s", sname, receiver, catcher.msgs[i]))
  endfunction

  virtual task inject_one(upli_parity_e sig);
    ualink_upli_config c;
    string receiver;
    bit    is_data = UPLI_PAR_DATA_MASK[sig];
    bit [3:0] wr_err, rd_err, exp_wr, exp_rd;

    c = sender_cfg(sig, receiver);
    catcher.msgs.delete();
    catcher.n_sb    = 0;
    catcher.sb_text = is_data ? "DATA ERROR" : "";
    c.parity_err_inj[sig] = is_data ? 2 : 1;   // data: beat 1
    write_and_read(600ns);

    if (c.parity_err_inj[sig] != 0)
      `uvm_error("UPLI_PARITY_TEST", $sformatf("%s was never driven, so not tested", ualink_upli_common::parity_name(sig)))
    c.parity_err_inj[sig] = 0;
    check_report(sig, receiver);
    if (rsp_q.size() != 2 || breq_q.size() != 2)
      `uvm_error("UPLI_PARITY_TEST", $sformatf("%s: B got %0d request(s) and A %0d response(s), expected 2 and 2",
                 ualink_upli_common::parity_name(sig), breq_q.size(), rsp_q.size()))

    // poison: only beat 1, only on the channel that was hit
    exp_wr = (sig inside {UPLI_PAR_ORIG_DATA, UPLI_PAR_ORIG_DATA_BYTE_EN}) ? 4'b0010 : 4'b0000;
    exp_rd = (sig == UPLI_PAR_RD_RSP_DATA) ? 4'b0010 : 4'b0000;
    foreach (breq_q[i]) wr_err |= breq_q[i].orig_data_beat_err;
    foreach (rsp_q[i])  rd_err |= rsp_q[i].rd_rsp_data_beat_err;
    if (wr_err != exp_wr || rd_err != exp_rd)
      `uvm_error("UPLI_PARITY_TEST", $sformatf("%s: poisoned beats at B (writes) %b, at A (reads) %b, expected %b and %b",
                 ualink_upli_common::parity_name(sig), wr_err, rd_err, exp_wr, exp_rd))
    catcher.sb_text = "";
  endtask

  virtual task run_phase(uvm_phase phase);
    upli_sb_rand_seq seq;
    ualink_upli_completer_transaction q;
    int unsigned got;

    phase.raise_objection(this);
    wait (m_cfg.upli_vif.upli_resetn === 1'b1);

    // 1. clean traffic
    seq = upli_sb_rand_seq::type_id::create("seq");
    seq.num_txns = num_txns;
    seq.rand_vc  = rand_vc;
    seq.start(m_env.upli_env.upli_orignator_agent[0].orig_sequencer);
    wait_rsps(num_txns, got);
    if (got != num_txns)
      `uvm_error("UPLI_PARITY_TEST", $sformatf("Only %0d of %0d responses reached A within %0t", got, num_txns, timeout))
    #200ns;   // last credits
    while (b_req_fifo.try_get(q)) ;
    `uvm_info("UPLI_PARITY_TEST", $sformatf("%0d clean requests done; now one parity error on each of the %0d signals", got, UPLI_PAR_NUM), UVM_LOW)

    // 2. one error per signal
    catcher.enable = 1;
    for (int s = 0; s < UPLI_PAR_NUM; s++) inject_one(upli_parity_e'(s));
    catcher.enable = 0;

    phase.drop_objection(this);
  endtask: run_phase

endclass: upli_parity_test

// ----------------------------------------------------------------------------
// [parity] upli_parity_drop_test : Drop Mode after a UPLI Control Error.
//   A does a Write and a Read (must work), then the same again while one control
//   parity signal is inverted once on link A0, then the same again. The agent
//   that received the error must report it once and drop everything from then on:
//   of the last Write and Read nothing may reach B and no response may reach A.
//   PASS = UVM_ERROR : 0 (provoked errors are printed as UVM_INFO, including the
//   scoreboard's INCOMPLETE lines for the dropped requests).
//
//   +PARITY_SIG=<n>   signal to invert, number from upli_parity_e
//                     (default 2 = ReqParity; not 6, 7 or 16, which are data errors)
// ----------------------------------------------------------------------------
class upli_parity_drop_test extends upli_parity_test;

  `uvm_component_utils(upli_parity_drop_test)

  function new(string name = "upli_parity_drop_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    set_drop_mode(1);
  endfunction

  virtual task run_phase(uvm_phase phase);
    int n = UPLI_PAR_REQ;
    upli_parity_e sig;
    ualink_upli_config c;
    string receiver;

    void'($value$plusargs("PARITY_SIG=%d", n));
    if (n < 0 || n >= UPLI_PAR_NUM || UPLI_PAR_DATA_MASK[n])
      `uvm_fatal("UPLI_PARITY_TEST", $sformatf("+PARITY_SIG=%0d is not a control parity signal", n))
    sig = upli_parity_e'(n);

    phase.raise_objection(this);
    wait (m_cfg.upli_vif.upli_resetn === 1'b1);

    write_and_read(1us);
    if (rsp_q.size() != 2 || breq_q.size() != 2)
      `uvm_error("UPLI_PARITY_TEST", $sformatf("Before the error: B got %0d request(s) and A %0d response(s), expected 2 and 2", breq_q.size(), rsp_q.size()))

    catcher.enable  = 1;
    catcher.sb_text = "INCOMPLETE";
    c = sender_cfg(sig, receiver);
    c.parity_err_inj[sig] = 1;
    write_and_read(1us);
    check_report(sig, receiver);

    write_and_read(1us);
    if (rsp_q.size() != 0 || breq_q.size() != 0)
      `uvm_error("UPLI_PARITY_TEST", $sformatf("%s in Drop Mode, but B still got %0d request(s) and A %0d response(s)",
                 receiver, breq_q.size(), rsp_q.size()))
    if (catcher.msgs.size() != 1)
      `uvm_error("UPLI_PARITY_TEST", $sformatf("%0d parity errors reported in all, expected 1", catcher.msgs.size()))
    `uvm_info("UPLI_PARITY_TEST", $sformatf("%s error put %s in Drop Mode; nothing passed after it",
              ualink_upli_common::parity_name(sig), receiver), UVM_LOW)

    phase.drop_objection(this);
  endtask: run_phase

endclass: upli_parity_drop_test

`endif // UPLI_PARITY_TEST_SV
