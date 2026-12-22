`ifndef UPLI_B2A_TEST_SV
`define UPLI_B2A_TEST_SV

// ----------------------------------------------------------------------------
// [b2a] upli_b2a_test : Accelerator B -> Accelerator A and back
//   Only B's application sends: NUM_TXNS random Writes/Reads (upli_sb_rand_seq:
//   overlapping, partial byte enables, 1..4 beats, random VC, half of the Reads
//   at any DW address), all queued at once.
//   Path:  B app orig --B0--> TL-B comp -> TL-A orig --A1--> A app comp
//   A's completer answers from A's memory (auto_response) and the responses
//   return the same way.
//   Checks:
//     - m_env.sb_b2a: tags, one response per request, every data byte, A's
//       memory at the end
//     - upli_credit_init_checker on links B0 and A1 (credit rules, spec 2.6)
//     - this test: B gets one WrRsp per Write and one RdRsp per Read; all
//       requests were compared on A1; no request appears in the direction A -> B
//       and B's own memory stays empty
//   PASS = UVM_ERROR : 0
//
//   +NUM_TXNS=<n>   requests per sending accelerator (default 64, 16..2000)
//   +SB_CORRUPT=1   self-test: after the traffic one byte of A's memory is changed
//                   behind the scoreboard's back and the block is read by B. The run
//                   MUST then FAIL with UPLI_SB errors for B->A.
// ----------------------------------------------------------------------------
class upli_b2a_test extends upli_p2p_test;

  `uvm_component_utils(upli_b2a_test)

  localparam int A = 0;
  localparam int B = 1;

  int unsigned num_txns    = 64;
  bit          a_sends     = 0;    // 1: A sends to B at the same time (upli_bidir_test)
  bit          sb_corrupt  = 0;

  uvm_tlm_analysis_fifo #(ualink_upli_orignator_transaction) b_rsp_fifo;   // a_rsp_fifo: upli_p2p_test

  upli_credit_init_checker chk_b0;
  upli_credit_init_checker chk_a1;

  // per sending accelerator (A, B)
  int unsigned n_wr[2], n_rd[2];           // sent
  int unsigned got_wr[2], got_rd[2];       // answered
  realtime     first_rsp[2], last_rsp[2];

  function new(string name = "upli_b2a_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    int unsigned v;
    super.build_phase(phase);        // credits of links A0 and B1, B answers
    void'($value$plusargs("NUM_TXNS=%d", num_txns));
    if ($value$plusargs("SB_CORRUPT=%d", v)) sb_corrupt = (v != 0);
    if (num_txns < 16)   num_txns = 16;     // the credit checkers need traffic on every channel
    if (num_txns > 2000) num_txns = 2000;   // keep tags unique
    timeout = 20us + num_txns * 1us;

    // Link B0: B app originator -> TL-B completer
    m_tl_cfg_b.comp_cfg[0].max_number_of_pool_request_cmd_credit[0] = 4;
    m_tl_cfg_b.comp_cfg[0].max_number_of_pool_orig_data_credit[0]   = 8;
    m_cfg_b.orig_cfg[0].max_number_of_pool_wr_rsp_credit[0]         = 4;   // B accepts responses
    m_cfg_b.orig_cfg[0].max_number_of_pool_rd_rsp_credit[0]         = 8;
    // Link A1: TL-A originator -> A app completer
    m_cfg.comp_cfg[0].max_number_of_pool_request_cmd_credit[0]      = 4;
    m_cfg.comp_cfg[0].max_number_of_pool_orig_data_credit[0]        = 8;
    m_cfg.comp_cfg[0].auto_response                                 = 1;   // A answers
    m_tl_cfg.orig_cfg[0].max_number_of_pool_wr_rsp_credit[0]        = 4;   // TL-A accepts A's responses
    m_tl_cfg.orig_cfg[0].max_number_of_pool_rd_rsp_credit[0]        = 8;

    b_rsp_fifo = new("b_rsp_fifo", this);

    chk_b0 = upli_credit_init_checker::type_id::create("chk_b0", this);
    chk_b0.link_name = "B0";
    chk_b0.vif       = m_cfg_b.upli_vif.get_orignator_if(0);
    chk_a1 = upli_credit_init_checker::type_id::create("chk_a1", this);
    chk_a1.link_name = "A1";
    chk_a1.vif       = m_cfg.upli_vif.get_orignator_if(1);
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    m_env.upli_env_b.upli_orignator_agent[0].orig_driver.rsp_out_ap.connect(b_rsp_fifo.analysis_export);
  endfunction

  protected function string side_s(int s);
    return (s == A) ? "A" : "B";
  endfunction

  protected function void count_rsp(int s, ualink_upli_orignator_transaction r);
    if (got_wr[s] + got_rd[s] == 0) first_rsp[s] = $realtime;
    last_rsp[s] = $realtime;
    if (r.wr_rsp_vld) got_wr[s] = got_wr[s] + 1;
    if (r.rd_rsp_vld) got_rd[s] = got_rd[s] + 1;
  endfunction

  // one accelerator queues its requests and waits for all responses.
  // Both sides use the same tags and the same address window on purpose: a request
  // or response that ends up in the wrong direction gives wrong data.
  protected task traffic(int s);
    upli_sb_rand_seq seq;
    ualink_upli_orignator_transaction r;

    seq = upli_sb_rand_seq::type_id::create({"seq_", side_s(s)});
    seq.num_txns  = num_txns;
    seq.rand_vc   = 1;
    seq.dw_rd_pct = 50;
    if (s == A) seq.start(m_env.upli_env.upli_orignator_agent[0].orig_sequencer);
    else        seq.start(m_env.upli_env_b.upli_orignator_agent[0].orig_sequencer);
    n_wr[s] = seq.n_wr;
    n_rd[s] = seq.n_rd;
    `uvm_info("UPLI_B2A", $sformatf("%s queued %0d Writes and %0d Reads for %s",
              side_s(s), n_wr[s], n_rd[s], side_s(1 - s)), UVM_LOW)

    fork begin
      fork
        while (got_wr[s] + got_rd[s] < num_txns) begin
          if (s == A) a_rsp_fifo.get(r);
          else        b_rsp_fifo.get(r);
          count_rsp(s, r);
        end
        #(timeout);
      join_any
      disable fork;
    end join

    if (got_wr[s] != n_wr[s] || got_rd[s] != n_rd[s])
      `uvm_error("UPLI_B2A", $sformatf("%s got %0d WrRsp and %0d RdRsp for %0d Writes and %0d Reads (timeout %0t)",
                 side_s(s), got_wr[s], got_rd[s], n_wr[s], n_rd[s], timeout))
    else
      `uvm_info("UPLI_B2A", $sformatf("%s got all %0d WrRsp and %0d RdRsp, from %0t to %0t",
                side_s(s), got_wr[s], got_rd[s], first_rsp[s], last_rsp[s]), UVM_LOW)
  endtask: traffic

  // self-test of the B->A scoreboard: this must make the run fail
  protected task corrupt_a_memory();
    upli_mem_wr_seq wr;
    upli_mem_rd_seq rd;
    ualink_upli_orignator_transaction r;
    ualink_upli_mem_model mem = m_cfg.comp_cfg[0].mem;
    bit [63:0] a = 64'h0000_3000_0000;
    bit [7:0]  d;
    bit        w;
    `uvm_info("UPLI_B2A", "SB_CORRUPT=1: changing one byte of A's memory behind the scoreboard; this run MUST FAIL with UPLI_SB errors", UVM_NONE)
    wr = upli_mem_wr_seq::type_id::create("corrupt_wr");
    wr.addr = a;  wr.num_beats = 1;
    wr.start(m_env.upli_env_b.upli_orignator_agent[0].orig_sequencer);
    b_rsp_fifo.get(r);
    d = mem.read_byte(a + 5, w);
    mem.write_byte(a + 5, ~d);
    rd = upli_mem_rd_seq::type_id::create("corrupt_rd");
    rd.addr = a;  rd.num_beats = 1;
    rd.start(m_env.upli_env_b.upli_orignator_agent[0].orig_sequencer);
    b_rsp_fifo.get(r);
  endtask: corrupt_a_memory

  virtual task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    wait (m_cfg.upli_vif.upli_resetn === 1'b1);

    fork
      traffic(B);
      if (a_sends) traffic(A);
    join

    if (sb_corrupt) begin
      fork begin
        fork
          corrupt_a_memory();
          #(timeout);
        join_any
        disable fork;
      end join
    end

    #100ns;
    phase.drop_objection(this);
  endtask: run_phase

  virtual function void check_phase(uvm_phase phase);
    int unsigned n_a2b = a_sends ? num_txns : 0;
    super.check_phase(phase);
    if (m_env.sb_b2a.n_fwd < num_txns)
      `uvm_error("UPLI_B2A", $sformatf("Only %0d of B's %0d requests were compared on link A1", m_env.sb_b2a.n_fwd, num_txns))
    if (m_env.sb_b2a.n_reads_e2e < n_rd[B])
      `uvm_error("UPLI_B2A", $sformatf("Read data of only %0d of B's %0d Reads was compared on link B0", m_env.sb_b2a.n_reads_e2e, n_rd[B]))
    if (m_env.sb_a2b.n_fwd != n_a2b)
      `uvm_error("UPLI_B2A", $sformatf("%0d request(s) went from A to B, expected %0d", m_env.sb_a2b.n_fwd, n_a2b))
    if (m_env.sb_a2b.n_reads_e2e != n_rd[A])
      `uvm_error("UPLI_B2A", $sformatf("Read data of %0d of A's %0d Reads was compared on link A0", m_env.sb_a2b.n_reads_e2e, n_rd[A]))
    if (!a_sends && m_cfg_b.comp_cfg[0].mem.num_bytes() != 0)
      `uvm_error("UPLI_B2A", $sformatf("B's memory holds %0d byte(s), but A sent no Write", m_cfg_b.comp_cfg[0].mem.num_bytes()))
  endfunction: check_phase

endclass: upli_b2a_test

// ----------------------------------------------------------------------------
// [b2a] upli_bidir_test : A and B send at the same time
//   The traffic of upli_b2a_test from both applications, NUM_TXNS requests each,
//   with the same tags and the same addresses in both directions. All four links
//   (A0, B1, B0, A1) are busy; each accelerator writes only the other's memory.
//   Checks: as upli_b2a_test, for both directions (sb_a2b, sb_b2a, credit checkers
//   on all four links), and that the two directions really overlapped in time.
//   PASS = UVM_ERROR : 0.   Plusargs as upli_b2a_test.
// ----------------------------------------------------------------------------
class upli_bidir_test extends upli_b2a_test;

  `uvm_component_utils(upli_bidir_test)

  upli_credit_init_checker chk_a0;
  upli_credit_init_checker chk_b1;

  function new(string name = "upli_bidir_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    a_sends = 1;
    chk_a0 = upli_credit_init_checker::type_id::create("chk_a0", this);
    chk_a0.link_name = "A0";
    chk_a0.vif       = m_cfg.upli_vif.get_orignator_if(0);
    chk_b1 = upli_credit_init_checker::type_id::create("chk_b1", this);
    chk_b1.link_name = "B1";
    chk_b1.vif       = m_cfg_b.upli_vif.get_orignator_if(1);
  endfunction

  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (first_rsp[A] >= last_rsp[B] || first_rsp[B] >= last_rsp[A])
      `uvm_error("UPLI_B2A", $sformatf("The two directions did not overlap: A's responses %0t to %0t, B's %0t to %0t",
                 first_rsp[A], last_rsp[A], first_rsp[B], last_rsp[B]))
  endfunction: check_phase

endclass: upli_bidir_test

`endif // UPLI_B2A_TEST_SV
