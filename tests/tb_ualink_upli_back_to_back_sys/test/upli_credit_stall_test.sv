`ifndef UPLI_CREDIT_STALL_TEST_SV
`define UPLI_CREDIT_STALL_TEST_SV

// ----------------------------------------------------------------------------
// [credit-stall] upli_credit_stall_test : requests wait because credits run out
//   A sends to B (A -> B -> A as in upli_p2p_test). The TL-A completer on link A0
//   keeps the credits of what it received (cfg.hold_*_credits, a receiver whose
//   buffers stay full) for STALL_CLKS clocks, then gives them back.
//
//   Part 1, no Request credits: 12 requests (Writes and Reads) are queued, but the
//     link has 4 Request credits. 4 requests go out, the other 8 wait.
//   Part 2, too few OrigData credits: 6 Writes of 3 beats and 6 Reads are queued on
//     8 OrigData credits. 2 Writes go out and 2 OrigData credits are left. The 3rd
//     Write waits although all 4 Request credits are back, because a Write needs
//     the credits of all its beats before it starts (spec 2.6). The requests
//     behind it wait too: the originator sends in order.
//
//   Checks on the signals of link A0, in each part:
//     - exactly the expected number of requests goes out, then none for STALL_CLKS
//     - the credits left are what makes the next request wait
//     - the first request after the stall comes after the first returned credit
//     - every request is answered once, with status OKAY
//   Also active: upli_credit_init_checker on A0 and B1 (no beat without a credit,
//   all credits returned at the end) and the scoreboard (all data).
//   PASS = UVM_ERROR : 0
//
//   +STALL_CLKS=<n>   length of each stall in clocks (default 100, 20..500)
//   +NO_STALL=1       self-test: the credits are not held back.
//                     The run MUST then FAIL with UPLI_CREDIT_STALL errors.
// ----------------------------------------------------------------------------
class upli_credit_stall_test extends upli_p2p_test;

  `uvm_component_utils(upli_credit_stall_test)

  localparam int REQ_CREDITS  = 4;
  localparam int DATA_CREDITS = 8;
  localparam int NUM_REQ      = 24;     // both parts; the tag is the request's number

  int unsigned stall_clks = 100;
  bit          no_stall   = 0;

  upli_credit_init_checker chk_a0;
  upli_credit_init_checker chk_b1;

  // link A0, counted by watch_a0()
  int unsigned clk_cnt;
  int unsigned n_req;            // requests seen
  int unsigned last_req_clk;     // clock of the last request
  bit          released;         // credits were given free, look for the restart
  int unsigned req_crd_clk;      // after the release: first Request credit ...
  int unsigned data_crd_clk;     // ... first OrigData credit ...
  int unsigned resume_clk;       // ... and first request (0 = not seen yet)

  // requests and responses, by tag
  int unsigned n_queued;
  int unsigned n_answered;
  bit          is_read[NUM_REQ];
  int unsigned answers[NUM_REQ];

  function new(string name = "upli_credit_stall_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    int unsigned v;
    super.build_phase(phase);
    void'($value$plusargs("STALL_CLKS=%d", stall_clks));
    if (stall_clks < 20)  stall_clks = 20;
    if (stall_clks > 500) stall_clks = 500;     // both parts fit in the Makefile's TIMEOUT
    if ($value$plusargs("NO_STALL=%d", v)) no_stall = (v != 0);
    if (no_stall)
      `uvm_info("UPLI_CREDIT_STALL", "NO_STALL=1: no credit is held back; this run MUST FAIL with UPLI_CREDIT_STALL errors", UVM_NONE)

    // Link A0: A app originator -> TL-A completer. The other credits: upli_p2p_test
    m_tl_cfg.comp_cfg[0].max_number_of_pool_request_cmd_credit[0] = REQ_CREDITS;
    m_tl_cfg.comp_cfg[0].max_number_of_pool_orig_data_credit[0]   = DATA_CREDITS;

    chk_a0 = upli_credit_init_checker::type_id::create("chk_a0", this);
    chk_a0.link_name = "A0";
    chk_a0.vif       = m_cfg.upli_vif.get_orignator_if(0);
    chk_b1 = upli_credit_init_checker::type_id::create("chk_b1", this);
    chk_b1.link_name = "B1";
    chk_b1.vif       = m_cfg_b.upli_vif.get_orignator_if(1);
  endfunction

  protected task watch_a0();
    forever begin
      @(chk_a0.vif.upli_orignator_mon_cb);
      clk_cnt = clk_cnt + 1;
      if (chk_a0.vif.upli_orignator_mon_cb.req_valid === 1'b1) begin
        n_req = n_req + 1;
        if (released && resume_clk == 0) resume_clk = clk_cnt;
        if (!released) last_req_clk = clk_cnt;
      end
      if (released && req_crd_clk == 0 && chk_a0.vif.upli_orignator_mon_cb.req_credit_vld[0] === 1'b1)
        req_crd_clk = clk_cnt;
      if (released && data_crd_clk == 0 && chk_a0.vif.upli_orignator_mon_cb.orig_data_credit_vld[0] === 1'b1)
        data_crd_clk = clk_cnt;
    end
  endtask: watch_a0

  protected task collect_answers();
    ualink_upli_orignator_transaction r;
    int unsigned t;
    forever begin
      a_rsp_fifo.get(r);
      t = r.rd_rsp_vld ? r.rd_rsp_tag : r.wr_rsp_tag;
      if (t >= n_queued || answers[t] != 0 || is_read[t] != r.rd_rsp_vld)
        `uvm_error("UPLI_CREDIT_STALL", $sformatf("Unexpected %s Tag=0x%0h", r.rd_rsp_vld ? "RdRsp" : "WrRsp", t))
      else begin
        answers[t] = 1;
        n_answered = n_answered + 1;
      end
      if ((r.rd_rsp_vld ? r.rd_rsp_status : r.wr_rsp_status) !== 0)
        `uvm_error("UPLI_CREDIT_STALL", $sformatf("Response Tag=0x%0h is not OKAY", t))
    end
  endtask: collect_answers

  protected task clocks(int unsigned n);
    repeat (n) @(chk_a0.vif.upli_orignator_mon_cb);
  endtask

  protected task send(upli_reqcmd_e cmd, bit [63:0] addr, int unsigned beats);
    upli_one_req_seq seq;
    seq = upli_one_req_seq::type_id::create($sformatf("seq_%0d", n_queued));
    seq.cmd       = cmd;
    seq.addr      = addr;
    seq.num_dw    = beats * 16;
    seq.num_beats = beats;
    seq.attr      = (cmd == UPLI_CMD_READ) ? 8'hFF : 8'h00;
    seq.tag       = n_queued;
    is_read[n_queued] = (cmd == UPLI_CMD_READ);
    n_queued = n_queued + 1;
    seq.start(m_env.upli_env.upli_orignator_agent[0].orig_sequencer);
  endtask: send

  // The requests of one part are queued and the credits are being held back.
  // exp_out : requests that still have credits.  req_left / data_left : credits the
  // originator must be left with.  what : the channel whose credits are missing.
  protected task stall(string what, int unsigned base, int unsigned exp_out, int req_left, int data_left);
    int unsigned waited, crd_clk;

    // all requests that have credits go out
    while (n_req - base < exp_out && waited < 500) begin
      clocks(1);
      waited = waited + 1;
    end

    // nothing may follow for STALL_CLKS clocks
    clocks(stall_clks);
    if (n_req - base != exp_out)
      `uvm_error("UPLI_CREDIT_STALL", $sformatf("%s stall: %0d request(s) went out on link A0, the credits are enough for %0d",
                 what, n_req - base, exp_out))
    if (chk_a0.left[0][0][4] != req_left || chk_a0.left[1][0][4] != data_left)
      `uvm_error("UPLI_CREDIT_STALL", $sformatf("%s stall: the originator has %0d Request and %0d OrigData credit(s), expected %0d and %0d",
                 what, chk_a0.left[0][0][4], chk_a0.left[1][0][4], req_left, data_left))
    `uvm_info("UPLI_CREDIT_STALL", $sformatf("%s stall at %0t: %0d request(s) sent, %0d waiting for %0d clocks; credits left: Request %0d, OrigData %0d",
              what, $time, n_req - base, n_queued - n_req, clk_cnt - last_req_clk,
              chk_a0.left[0][0][4], chk_a0.left[1][0][4]), UVM_LOW)

    // give the credits back: the rest must go out and be answered
    req_crd_clk  = 0;
    data_crd_clk = 0;
    resume_clk   = 0;
    released     = 1;
    m_tl_cfg.comp_cfg[0].hold_req_credits       = 0;
    m_tl_cfg.comp_cfg[0].hold_orig_data_credits = 0;
    waited = 0;
    while (waited < 1000 && (n_answered < n_queued || chk_a0.left[0][0][4] != REQ_CREDITS
                                                   || chk_a0.left[1][0][4] != DATA_CREDITS)) begin
      clocks(1);
      waited = waited + 1;
    end
    crd_clk = (data_left < DATA_CREDITS && req_left == REQ_CREDITS) ? data_crd_clk : req_crd_clk;
    if (n_answered != n_queued)
      `uvm_error("UPLI_CREDIT_STALL", $sformatf("%s stall: only %0d of %0d requests were answered after the credits came back",
                 what, n_answered, n_queued))
    if (crd_clk == 0 || resume_clk <= crd_clk)
      `uvm_error("UPLI_CREDIT_STALL", $sformatf("%s stall: the next request (clock %0d) did not wait for the returned credit (clock %0d); 0 = not seen",
                 what, resume_clk, crd_clk))
    else if (resume_clk - last_req_clk <= stall_clks)
      `uvm_error("UPLI_CREDIT_STALL", $sformatf("%s stall: only %0d clocks without a request, expected more than %0d",
                 what, resume_clk - last_req_clk, stall_clks))
    else
      `uvm_info("UPLI_CREDIT_STALL", $sformatf("%s stall over: %0d clocks between two requests, restart %0d clock(s) after the first returned credit, all %0d requests answered",
                what, resume_clk - last_req_clk, resume_clk - crd_clk, n_queued), UVM_LOW)
    released = 0;
  endtask: stall

  virtual task run_phase(uvm_phase phase);
    int unsigned base;

    phase.raise_objection(this);
    m_tl_cfg.comp_cfg[0].hold_req_credits = !no_stall;   // the initial credits still come
    wait (m_cfg.upli_vif.upli_resetn === 1'b1);
    fork
      watch_a0();
      collect_answers();
    join_none

    // Part 1: each Write is followed by a Read of the same block
    for (int i = 0; i < 6; i++) begin
      send(UPLI_CMD_WRITE, 64'h1_0000 + 64*i, 1);
      send(UPLI_CMD_READ,  64'h1_0000 + 64*i, 1);
    end
    // the 4 requests are Write, Read, Write, Read: 2 OrigData credits, which come back
    stall("Request credit", 0, REQ_CREDITS, 0, DATA_CREDITS);

    // Part 2: 3-beat Writes, then Reads of the same blocks
    base = n_req;
    m_tl_cfg.comp_cfg[0].hold_orig_data_credits = !no_stall;
    for (int i = 0; i < 6; i++) send(UPLI_CMD_WRITE, 64'h2_0000 + 256*i, 3);
    for (int i = 0; i < 6; i++) send(UPLI_CMD_READ,  64'h2_0000 + 256*i, 3);
    stall("OrigData credit", base, DATA_CREDITS / 3, REQ_CREDITS, DATA_CREDITS % 3);

    #100ns;
    phase.drop_objection(this);
  endtask: run_phase

endclass: upli_credit_stall_test

`endif // UPLI_CREDIT_STALL_TEST_SV
