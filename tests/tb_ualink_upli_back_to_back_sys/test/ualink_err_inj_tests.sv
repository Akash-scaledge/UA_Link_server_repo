`ifndef UALINK_ERR_INJ_TESTS_SV
`define UALINK_ERR_INJ_TESTS_SV

// ----------------------------------------------------------------------------
// ualink_exp_err_catcher : takes errors that a test provokes on purpose out of the
//   UVM_ERROR count. They are printed as UVM_INFO. Every expect_err() must be seen at
//   least once; allow_err() is for what may follow from it.
// ----------------------------------------------------------------------------
class ualink_exp_err_catcher extends uvm_report_catcher;

  protected string       m_ids[$], m_texts[$];
  protected bit          m_must[$];
  protected int unsigned m_seen[$];

  function new(string name = "ualink_exp_err_catcher");
    super.new(name);
  endfunction

  virtual function void expect_err(string id, string text);
    add_rule(id, text, 1);
  endfunction

  virtual function void allow_err(string id, string text = "");
    add_rule(id, text, 0);
  endfunction

  protected function void add_rule(string id, string text, bit must);
    m_ids.push_back(id);
    m_texts.push_back(text);
    m_must.push_back(must);
    m_seen.push_back(0);
  endfunction

  virtual function action_e catch();
    bit found;
    if (get_severity() != UVM_ERROR) return THROW;
    foreach (m_ids[i])
      if (get_id() == m_ids[i] && (m_texts[i] == "" || upli_parity_catcher::has(get_message(), m_texts[i]))) begin
        m_seen[i] = m_seen[i] + 1;
        found = 1;
      end
    if (found) begin
      set_severity(UVM_INFO);
      set_action(UVM_DISPLAY);
    end
    return THROW;
  endfunction

  // the expected errors that did not come, "" = none
  virtual function string missing();
    missing = "";
    foreach (m_ids[i])
      if (m_must[i] && m_seen[i] == 0) missing = {missing, " [", m_ids[i], "] ", m_texts[i], ";"};
  endfunction

endclass: ualink_exp_err_catcher

// ----------------------------------------------------------------------------
// ualink_err_inj_base_test : one error per run, sent by the injector of one layer
//   1. clean random traffic A -> B -> A
//   2. the injector is armed for one error, then traffic again
//   3. unless the error ends the traffic (goes_on = 0): clean traffic once more
//   Checked: the injector hit exactly once, the VIP reported what setup() expects and
//   nothing else, and the right number of responses reached A.  PASS = UVM_ERROR : 0
//
//   +INJ=<name>     which error, see setup() of each test. Default: the first one
//   "make regress_inj" runs all of them.
// ----------------------------------------------------------------------------
class ualink_err_inj_base_test extends upli_sb_rand_test;

  `uvm_component_utils(ualink_err_inj_base_test)

  ualink_exp_err_catcher catcher;
  ualink_err_trigger     trigger;            // of the injector, set by setup()

  string       inj     = "";
  int unsigned n_txns  = 24;                 // requests of step 2
  int unsigned wr_pct  = 50;
  int unsigned n_lost  = 0;                  // responses that never reach A
  bit          goes_on = 1;
  protected int unsigned m_tag;

  function new(string name = "ualink_err_inj_base_test", uvm_component parent = null);
    super.new(name, parent);
    num_txns = 16;
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    timeout = 30us;
    void'($value$plusargs("INJ=%s", inj));
    catcher = new("catcher");
    uvm_report_cb::add(null, catcher);
    // Parity errors are only reported, so the link stays usable.
    m_cfg.orig_cfg[0].parity_drop_mode      = 0;
    m_tl_cfg.comp_cfg[0].parity_drop_mode   = 0;
    m_tl_cfg_b.orig_cfg[0].parity_drop_mode = 0;
    m_cfg_b.comp_cfg[0].parity_drop_mode    = 0;
  endfunction

  // Creates the injector, adds it to a component, and says what must happen.
  virtual function void setup();
    `uvm_fatal("INJ_TEST", "run one of the derived tests")
  endfunction

  function void bad_name();
    `uvm_fatal("INJ_TEST", $sformatf("+INJ=%s is not known to %s", inj, get_type_name()))
  endfunction

  virtual function void end_of_elaboration_phase(uvm_phase phase);
    super.end_of_elaboration_phase(phase);
    setup();
  endfunction

  virtual task traffic(int unsigned n, int unsigned writes, int unsigned lost);
    upli_sb_rand_seq seq = upli_sb_rand_seq::type_id::create("seq");
    int unsigned     got;
    seq.num_txns    = n;
    seq.wr_pct      = writes;
    seq.partial_pct = 0;                     // every data bit counts
    seq.tag_base    = m_tag;
    m_tag          += n;
    seq.start(m_env.upli_env.upli_orignator_agent[0].orig_sequencer);
    wait_rsps(n, got);                       // with lost responses until the timeout
    if (got != n - lost)
      `uvm_error("INJ_TEST", $sformatf("%0d of %0d responses reached A, expected %0d", got, n, n - lost))
    #1us;                                    // credits, Acks
  endtask

  // More checks when the traffic with the error is over
  virtual function void check_injection();
  endfunction

  virtual task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    wait (m_cfg.upli_vif.upli_resetn === 1'b1);
    traffic(num_txns, 50, 0);
    trigger.arm();
    traffic(n_txns, wr_pct, n_lost);
    if (trigger.n_hit != 1)
      `uvm_error("INJ_TEST", $sformatf("%s: %0d error(s) injected, expected 1", inj, trigger.n_hit))
    check_injection();
    if (goes_on) traffic(num_txns, 50, 0);
    phase.drop_objection(this);
  endtask: run_phase

  // The checks at the end of the test have run in check_phase.
  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    if (catcher.missing() != "")
      `uvm_error("INJ_TEST", $sformatf("%s was not detected, missing:%s", inj, catcher.missing()))
    else
      `uvm_info("INJ_TEST", $sformatf("INJ=%s: injected once and handled as expected", inj), UVM_LOW)
  endfunction

endclass: ualink_err_inj_base_test

// ----------------------------------------------------------------------------
// upli_err_inj_test : errors on the UPLI links A0 (A - TL-A) and B1 (TL-B - B)
// ----------------------------------------------------------------------------
class upli_err_inj_test extends ualink_err_inj_base_test;

  `uvm_component_utils(upli_err_inj_test)

  ualink_upli_err_injector injector;
  protected int m_credits;                   // expected change of A's Request credits

  function new(string name = "upli_err_inj_test", uvm_component parent = null);
    super.new(name, parent);
    inj = "PARITY";
  endfunction

  virtual function void setup();
    ualink_upli_originator_driver a_orig  = m_env.upli_env.upli_orignator_agent[0].orig_driver;
    ualink_upli_completer_driver  tl_comp = m_env.tl_env.tl_rx_agent.comp_driver;
    ualink_upli_originator_driver tl_orig = m_env.tl_env_b.tl_tx_agent.orig_driver;
    ualink_upli_completer_driver  b_comp  = m_env.upli_env_b.upli_completer_agent[0].comp_driver;

    injector = ualink_upli_err_injector::type_id::create("injector");
    trigger  = injector.trigger;
    case (inj)
      "PARITY": begin
        ualink_upli_orig_drv_cbs::add(a_orig, injector);
        injector.kind       = UPLI_INJ_PARITY;
        injector.parity_sig = UPLI_PAR_REQ;
        catcher.expect_err("UPLI_PARITY", "ReqParity error");
      end
      "POISON": begin
        ualink_upli_orig_drv_cbs::add(a_orig, injector);
        injector.kind = UPLI_INJ_POISON;
        catcher.expect_err("UPLI_SB", "OrigDataError set");
      end
      "RD_POISON": begin
        ualink_upli_comp_drv_cbs::add(b_comp, injector);
        injector.kind = UPLI_INJ_POISON;
        catcher.expect_err("UPLI_SB", "RdRspDataError set");
      end
      "DATA_BIT": begin
        ualink_upli_orig_drv_cbs::add(tl_orig, injector);
        injector.kind   = UPLI_INJ_DATA_BIT;
        injector.bit_no = 77;
        catcher.expect_err("UPLI_SB", "FWD MISMATCH");
        catcher.allow_err("UPLI_SB", "DATA MISMATCH");     // when it is read before the next Write
        catcher.allow_err("UPLI_SB", "MEMORY:");
      end
      "RD_DATA_BIT": begin
        ualink_upli_comp_drv_cbs::add(b_comp, injector);
        injector.kind = UPLI_INJ_DATA_BIT;
        catcher.expect_err("UPLI_SB", "DATA MISMATCH");
      end
      "BAD_OFFSET": begin
        ualink_upli_orig_drv_cbs::add(a_orig, injector);
        injector.kind = UPLI_INJ_BAD_OFFSET;
        catcher.expect_err("UPLI_SB", "BEAT ORDER");
      end
      "NO_LAST": begin                       // TL-A waits for more data for ever
        ualink_upli_orig_drv_cbs::add(a_orig, injector);
        injector.kind = UPLI_INJ_NO_LAST;
        n_txns = 1;  wr_pct = 100;  n_lost = 1;  goes_on = 0;
        catcher.expect_err("UPLI_SB", "LAST MISSING");
        catcher.expect_err("UPLI_SB", "INCOMPLETE");
      end
      "BAD_STATUS": begin
        ualink_upli_comp_drv_cbs::add(b_comp, injector);
        injector.kind = UPLI_INJ_BAD_STATUS;
        catcher.expect_err("UPLI_SB", "STATUS");
      end
      "BAD_TAG": begin
        ualink_upli_comp_drv_cbs::add(tl_comp, injector);
        injector.kind = UPLI_INJ_BAD_TAG;
        catcher.expect_err("UPLI_SB", "NO MATCHING REQUEST");
        catcher.expect_err("UPLI_SB", "INCOMPLETE");
      end
      "DROP": begin
        ualink_upli_comp_drv_cbs::add(b_comp, injector);
        injector.kind = UPLI_INJ_DROP;
        n_lost = 1;
        catcher.expect_err("UPLI_SB", "INCOMPLETE");
      end
      // The VIP has no check for the number of credits, so these look at A's counter.
      "LOSE_CREDIT": begin
        ualink_upli_comp_drv_cbs::add(tl_comp, injector);
        injector.kind = UPLI_INJ_LOSE_CREDIT;
        m_credits = -1;
      end
      "EXTRA_CREDIT": begin
        ualink_upli_comp_drv_cbs::add(tl_comp, injector);
        injector.kind = UPLI_INJ_EXTRA_CREDIT;
        m_credits = 1;
      end
      default: bad_name();
    endcase
  endfunction

  virtual function void check_injection();
    int have = m_env.upli_env.upli_orignator_agent[0].active_common.upli_req_channel_credit_pool[0];
    int exp  = int'(m_tl_cfg.comp_cfg[0].max_number_of_pool_request_cmd_credit[0]) + m_credits;
    if (have != exp)
      `uvm_error("INJ_TEST", $sformatf("%s: A has %0d Request credit(s), expected %0d", inj, have, exp))
  endfunction

endclass: upli_err_inj_test

// ----------------------------------------------------------------------------
// ualink_tl_err_inj_test : errors from the transmitter of TL-A (requests) or of TL-B
//   (responses, credits)
// ----------------------------------------------------------------------------
class ualink_tl_err_inj_test extends ualink_err_inj_base_test;

  `uvm_component_utils(ualink_tl_err_inj_test)

  ualink_tl_err_injector injector;

  function new(string name = "ualink_tl_err_inj_test", uvm_component parent = null);
    super.new(name, parent);
    inj = "FLIT_BIT";
  endfunction

  // one Read, and its request is not answered
  protected function void one_lost_read();
    n_txns = 1;  wr_pct = 0;  n_lost = 1;  goes_on = 0;
    catcher.expect_err("UPLI_SB", "INCOMPLETE");
  endfunction

  virtual function void setup();
    ualink_tl_tx_flit_transactor tx_a = m_env.tl_env.tl_core.tx_transactor;
    ualink_tl_tx_flit_transactor tx_b = m_env.tl_env_b.tl_core.tx_transactor;
    bit from_b = 0;

    injector = ualink_tl_err_injector::type_id::create("injector");
    trigger  = injector.trigger;
    case (inj)
      "FLIT_BIT": begin                      // the upper half of a Read is a NOP
        one_lost_read();
        injector.kind   = TL_INJ_FLIT_BIT;
        injector.bit_no = 511;
        catcher.expect_err("TL_RX", "upper half must be a NOP");
      end
      "DROP_FLIT": begin
        one_lost_read();
        injector.kind = TL_INJ_DROP_FLIT;
        catcher.expect_err("TL_FC", "credits do not add up");
      end
      "BAD_FTYPE": begin
        one_lost_read();
        injector.kind = TL_INJ_BAD_FTYPE;
        catcher.expect_err("TL_RX", "illegal field type");
      end
      "BAD_CMD": begin
        one_lost_read();
        injector.kind = TL_INJ_BAD_CMD;
        catcher.expect_err("TL_RX", "request command 0x00 is not supported");
      end
      "DROP_PACKET": begin
        injector.kind = TL_INJ_DROP_PACKET;
        n_lost = 1;
        catcher.expect_err("UPLI_SB", "INCOMPLETE");
      end
      "POISON": begin
        injector.kind = TL_INJ_POISON;
        catcher.expect_err("UPLI_SB", "OrigDataError set");
      end
      "DATA_BIT": begin
        injector.kind   = TL_INJ_DATA_BIT;
        injector.bit_no = 300;
        catcher.expect_err("UPLI_SB", "FWD MISMATCH");
        catcher.allow_err("UPLI_SB", "DATA MISMATCH");
        catcher.allow_err("UPLI_SB", "MEMORY:");
      end
      "BAD_STATUS": begin
        from_b = 1;
        injector.kind = TL_INJ_BAD_STATUS;
        catcher.expect_err("UPLI_SB", "STATUS");
      end
      "BAD_TAG": begin
        from_b = 1;
        injector.kind = TL_INJ_BAD_TAG;
        catcher.expect_err("UPLI_SB", "NO MATCHING REQUEST");
        catcher.expect_err("UPLI_SB", "INCOMPLETE");
      end
      "LOSE_CREDITS": begin
        from_b = 1;
        injector.kind = TL_INJ_LOSE_CREDITS;
        catcher.expect_err("TL_FC", "credits do not add up");
      end
      default: bad_name();
    endcase
    ualink_tl_tx_cbs::add(from_b ? tx_b : tx_a, injector);
  endfunction

endclass: ualink_tl_err_inj_test

// ----------------------------------------------------------------------------
// ualink_dl_err_inj_test : errors on the DL Flits from A to B, which the replay must
//   repair: nothing is lost above the DL. TL_FLIT_BIT is an error that the DL of B makes
//   after its checks, so only the layers above can find it.
// ----------------------------------------------------------------------------
class ualink_dl_err_inj_test extends ualink_err_inj_base_test;

  `uvm_component_utils(ualink_dl_err_inj_test)

  ualink_dl_err_injector injector;
  protected int unsigned m_n_replays = 1;

  function new(string name = "ualink_dl_err_inj_test", uvm_component parent = null);
    super.new(name, parent);
    inj = "CRC";
  endfunction

  virtual function void setup();
    injector = ualink_dl_err_injector::type_id::create("injector");
    trigger  = injector.trigger;
    ualink_dl_cbs::add((inj == "TL_FLIT_BIT") ? m_env.dl_b : m_env.dl_a, injector);
    case (inj)
      "CRC":  injector.kind = UALINK_DL_INJ_CRC;
      "DROP": injector.kind = UALINK_DL_INJ_DROP;
      "BAD_SEQ": begin
        injector.kind = UALINK_DL_INJ_BAD_SEQ;
        injector.sel  = ualink_dl_err_injector::SEL_ANY;    // Explicit Flits are rare
      end
      "BAD_OP": begin
        injector.kind = UALINK_DL_INJ_BAD_OP;
        catcher.expect_err("DL_RX_HDR", "reserved op code");
      end
      "TL_FLIT_BIT": begin                   // the upper half of a Read is a NOP
        injector.kind   = UALINK_DL_INJ_TL_FLIT_BIT;
        injector.bit_no = 511;
        n_txns = 1;  wr_pct = 0;  n_lost = 1;  goes_on = 0;
        m_n_replays = 0;
        catcher.expect_err("TL_DL", "changed in the DL");
        catcher.expect_err("TL_RX", "upper half must be a NOP");
        catcher.expect_err("UPLI_SB", "INCOMPLETE");
      end
      default: bad_name();
    endcase
  endfunction

  virtual function void check_injection();
    int unsigned n = m_env.dl_a.tx_agent.tx_ctrl.n_replays;
    if (n != m_n_replays)
      `uvm_error("INJ_TEST", $sformatf("%s: %0d replay(s), expected %0d", inj, n, m_n_replays))
  endfunction

endclass: ualink_dl_err_inj_test

`endif // UALINK_ERR_INJ_TESTS_SV
