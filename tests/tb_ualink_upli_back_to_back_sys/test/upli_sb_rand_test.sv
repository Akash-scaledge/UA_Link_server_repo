`ifndef UPLI_SB_RAND_TEST_SV
`define UPLI_SB_RAND_TEST_SV

// ----------------------------------------------------------------------------
// [upli-sb] upli_sb_rand_test : random write/read traffic A -> B -> A, checked
//   by the scoreboard (m_env.sb_a2b), not by the test.
//   upli_sb_rand_seq queues NUM_TXNS random Writes/Reads (default 64) over a
//   1 KB window (overlapping, partial byte enables, 1..4 beats), all queued at
//   once, so many are outstanding. The test only waits for every response.
//   The scoreboard checks each RdRsp byte against its reference memory, on B1
//   and again on A0, tag matching, one response per request, and B's memory
//   at the end.  PASS = UVM_ERROR : 0.
//
//   +NUM_TXNS=<n>   number of requests (default 64)
//   +SB_CORRUPT=1   self-test of the scoreboard: after the traffic, one byte of
//                   B's memory is changed behind the scoreboard's back and the
//                   block is read. The run MUST then FAIL with UPLI_SB errors
//                   (DATA MISMATCH on B1 and A0, MEMORY at the end).
// ----------------------------------------------------------------------------
class upli_sb_rand_test extends upli_p2p_test;

  `uvm_component_utils(upli_sb_rand_test)

  int unsigned num_txns   = 64;
  bit          sb_corrupt = 0;
  bit          rand_vc    = 0;   // [credit-init] random ReqVC (upli_credit_init_test)
  bit          rand_pool  = 0;   // [spec-fix] random ReqPool, needs VC credits (upli_vc_credit_test)
  int unsigned dw_rd_pct  = 0;   // [spec-fix] % of Reads with any DW address and length

  function new(string name = "upli_sb_rand_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    int unsigned v;
    super.build_phase(phase);
    void'($value$plusargs("NUM_TXNS=%d", num_txns));
    if ($value$plusargs("SB_CORRUPT=%d", v)) sb_corrupt = (v != 0);
    if (num_txns < 1)    num_txns = 1;
    if (num_txns > 2000) num_txns = 2000;   // keep tags unique
    timeout = 20us + num_txns * 1us;
  endfunction

  // wait for n responses on A; returns how many arrived before the timeout
  virtual task wait_rsps(int unsigned n, output int unsigned got);
    ualink_upli_orignator_transaction r;
    got = 0;
    fork begin
      fork
        while (got < n) begin
          a_rsp_fifo.get(r);
          got++;
        end
        #(timeout);
      join_any
      disable fork;
    end join
  endtask

  virtual task run_phase(uvm_phase phase);
    upli_sb_rand_seq seq;
    upli_mem_wr_seq  wr;
    upli_mem_rd_seq  rd;
    ualink_upli_mem_model mem;
    bit [63:0]   a;
    bit [7:0]    d;
    bit          w;
    int unsigned got;

    phase.raise_objection(this);
    wait (m_cfg.upli_vif.upli_resetn === 1'b1);
    mem = m_cfg_b.comp_cfg[0].mem;

    seq = upli_sb_rand_seq::type_id::create("seq");
    seq.num_txns = num_txns;
    seq.rand_vc  = rand_vc;
    seq.rand_pool = rand_pool;   // [spec-fix]
    seq.dw_rd_pct = dw_rd_pct;
    seq.start(m_env.upli_env.upli_orignator_agent[0].orig_sequencer);
    `uvm_info("UPLI_SB_TEST", $sformatf("A queued %0d Writes and %0d Reads for B", seq.n_wr, seq.n_rd), UVM_LOW)

    wait_rsps(num_txns, got);
    if (got != num_txns)
      `uvm_error("UPLI_SB_TEST", $sformatf("Only %0d of %0d responses reached A within %0t", got, num_txns, timeout))
    else
      `uvm_info("UPLI_SB_TEST", $sformatf("All %0d responses reached A; data was checked by the scoreboard", got), UVM_LOW)

    if (sb_corrupt) begin
      `uvm_info("UPLI_SB_TEST", "SB_CORRUPT=1: changing one byte of B's memory behind the scoreboard; this run MUST FAIL with UPLI_SB errors", UVM_NONE)
      a  = 64'h0000_3000_0000;
      wr = upli_mem_wr_seq::type_id::create("corrupt_wr");
      wr.addr = a; wr.num_beats = 1;
      wr.start(m_env.upli_env.upli_orignator_agent[0].orig_sequencer);
      wait_rsps(1, got);
      d = mem.read_byte(a + 5, w);
      mem.write_byte(a + 5, ~d);
      rd = upli_mem_rd_seq::type_id::create("corrupt_rd");
      rd.addr = a; rd.num_beats = 1;
      rd.start(m_env.upli_env.upli_orignator_agent[0].orig_sequencer);
      wait_rsps(1, got);
    end

    #100ns;
    phase.drop_objection(this);
  endtask: run_phase

endclass: upli_sb_rand_test

`endif // UPLI_SB_RAND_TEST_SV
