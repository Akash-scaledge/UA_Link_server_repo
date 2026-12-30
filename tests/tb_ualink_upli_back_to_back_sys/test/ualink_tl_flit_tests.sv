`ifndef UALINK_TL_FLIT_TESTS_SV
`define UALINK_TL_FLIT_TESTS_SV

// ----------------------------------------------------------------------------
// ualink_tl_flit_test : Write and Read, TL to TL over FLITs, the whole path
//   For A -> B and then for B -> A: a 64-byte Write to 0x1000 and a 64-byte Read of
//   it, one at a time. Checks the number and the content of the FLITs:
//     Write 2, Write Response 1, Read 1, Read Response 2
//   The scoreboards check the data at the target and back at the requester.
//   PASS = UVM_ERROR : 0
// ----------------------------------------------------------------------------
class ualink_tl_flit_test extends upli_p2p_test;

  `uvm_component_utils(ualink_tl_flit_test)

  uvm_tlm_analysis_fifo #(ualink_upli_orignator_transaction) b_rsp_fifo;   // responses at B
  uvm_tlm_analysis_fifo #(ualink_tl_transaction) flits_ab, flits_ba;

  function new(string name = "ualink_tl_flit_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    // upli_p2p_test sets up A -> B; the same for B -> A
    m_tl_cfg_b.comp_cfg[0].max_number_of_pool_request_cmd_credit[0] = 4;
    m_tl_cfg_b.comp_cfg[0].max_number_of_pool_orig_data_credit[0]   = 8;
    m_cfg_b.orig_cfg[0].max_number_of_pool_wr_rsp_credit[0]         = 4;
    m_cfg_b.orig_cfg[0].max_number_of_pool_rd_rsp_credit[0]         = 8;
    m_cfg.comp_cfg[0].max_number_of_pool_request_cmd_credit[0]      = 4;
    m_cfg.comp_cfg[0].max_number_of_pool_orig_data_credit[0]        = 8;
    m_cfg.comp_cfg[0].auto_response                                 = 1;
    m_tl_cfg.orig_cfg[0].max_number_of_pool_wr_rsp_credit[0]        = 4;
    m_tl_cfg.orig_cfg[0].max_number_of_pool_rd_rsp_credit[0]        = 8;
    b_rsp_fifo = new("b_rsp_fifo", this);
    flits_ab   = new("flits_ab", this);
    flits_ba   = new("flits_ba", this);
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    m_env.upli_env_b.upli_orignator_agent[0].orig_driver.rsp_out_ap.connect(b_rsp_fifo.analysis_export);
    if (m_env.tl_passthrough) `uvm_fatal("TL_FLIT_TEST", "this test needs FLITs, remove +TL_PASSTHROUGH")
    m_env.tl_link_a2b.flit_ap.connect(flits_ab.analysis_export);
    m_env.tl_link_b2a.flit_ap.connect(flits_ba.analysis_export);
  endfunction

  // The UPLI drivers need a new item at a clocking event, else its first beat is lost.
  task idle(time t);
    virtual ualink_upli_orignator_interface v = m_cfg.upli_vif.get_orignator_if(0);
    #(t * m_sys_cfg.num_ports());   // [ports] a narrower port is slower
    @(v.upli_orignator_mon_cb);
  endtask

  function uvm_sequencer_base app_sequencer(bit from_b);
    if (from_b) return m_env.upli_env_b.upli_orignator_agent[0].orig_sequencer;
    return m_env.upli_env.upli_orignator_agent[0].orig_sequencer;
  endfunction

  task get_rsp(bit from_b, output ualink_upli_orignator_transaction r);
    r = null;
    fork begin
      fork
        if (from_b) b_rsp_fifo.get(r); else a_rsp_fifo.get(r);
        #(timeout);
      join_any
      disable fork;
    end join
    if (r == null) `uvm_error("TL_FLIT_TEST", $sformatf("no response within %0t", timeout))
  endtask

  // the FLITs of one direction without those that only carry credits
  function void packet_flits(uvm_tlm_analysis_fifo #(ualink_tl_transaction) f, output logic [511:0] q[$]);
    ualink_tl_transaction t;
    bit in_packet = 0;
    q.delete();
    while (f.try_get(t)) begin
      if (q.size() == 0 && t.data_64B[0][255:224] == 0 && t.data_64B[0][127:124] == 0 && t.data_64B[0][63:60] == 0) continue;
      q.push_back(t.data_64B[0]);
    end
    // credits sent behind the packet
    while (q.size() > 0 && q[$][511:32] == 0 && q[$][31:28] == 0) void'(q.pop_back());
  endfunction

  function void check_flits(string what, logic [511:0] got[$], logic [511:0] exp[$]);
    if (got.size() != exp.size())
      `uvm_error("TL_FLIT_TEST", $sformatf("%s: %0d FLIT(s), expected %0d", what, got.size(), exp.size()))
    else begin
      foreach (exp[i])
        if (got[i] !== exp[i])
          `uvm_error("TL_FLIT_TEST", $sformatf("%s: FLIT %0d is\n%0128h, expected\n%0128h", what, i, got[i], exp[i]))
      `uvm_info("TL_FLIT_TEST", $sformatf("%s: %0d FLIT(s) as expected", what, got.size()), UVM_LOW)
    end
  endfunction

  virtual task write_read(bit from_b);
    upli_mem_wr_seq wr;
    upli_mem_rd_seq rd;
    ualink_upli_orignator_transaction r;
    logic [511:0]   q[$], e[$], d;
    logic [127:0]   f;
    logic [63:0]    s;
    string          dir = from_b ? "B->A" : "A->B";
    uvm_tlm_analysis_fifo #(ualink_tl_transaction) fwd, bwd;
    fwd = from_b ? flits_ba : flits_ab;
    bwd = from_b ? flits_ab : flits_ba;
    fwd.flush();
    bwd.flush();

    wr = upli_mem_wr_seq::type_id::create("wr");
    wr.addr = 'h1000;  wr.num_beats = 1;  wr.partial_be = 1;
    wr.start(app_sequencer(from_b));
    get_rsp(from_b, r);
    if (r == null) return;
    idle(200ns);
    d = wr.req.orig_data[0];
    f = {4'h1, 6'h28, wr.req.req_vc, wr.req.req_asi, wr.req.req_tag, 1'b1, wr.req.req_attr, wr.req.req_len,
         wr.req.req_meta_data, 55'h400, wr.req.req_src_phys_acc_id, wr.req.req_dst_phys_acc_id, 5'b0};
    e = '{{d[255:0], f, 128'b0}, {192'b0, wr.req.orig_data_byte_en[0], d[511:256]}};
    packet_flits(fwd, q);
    check_flits({dir, " Write"}, q, e);
    s = {4'h2, r.wr_rsp_vc, wr.req.req_tag, 1'b1, 2'b0, 2'b0, 4'b0, 1'b0, 1'b0,
         r.wr_rsp_src_phys_acc_id, r.wr_rsp_dst_phys_acc_id, 16'b0};
    e = '{{256'b0, s, 192'b0}};
    packet_flits(bwd, q);
    check_flits({dir, " Write Response"}, q, e);

    rd = upli_mem_rd_seq::type_id::create("rd");
    rd.addr = 'h1000;  rd.num_beats = 1;
    rd.start(app_sequencer(from_b));
    get_rsp(from_b, r);
    if (r == null) return;
    idle(200ns);
    f = {4'h1, 6'h03, rd.req.req_vc, rd.req.req_asi, rd.req.req_tag, 1'b1, rd.req.req_attr, rd.req.req_len,
         rd.req.req_meta_data, 55'h400, rd.req.req_src_phys_acc_id, rd.req.req_dst_phys_acc_id, 3'b0, rd.req.req_num_beats};
    e = '{{256'b0, f, 128'b0}};
    packet_flits(fwd, q);
    check_flits({dir, " Read"}, q, e);
    d = r.rd_rsp_data[0];
    s = {4'h2, r.rd_rsp_vc, rd.req.req_tag, 1'b1, 2'b0, 2'b0, 4'b0, 1'b1, 1'b1,
         r.rd_rsp_src_phys_acc_id, r.rd_rsp_dst_phys_acc_id, 16'b0};
    e = '{{d[255:0], s, 192'b0}, {d[511:256], 256'b0}};
    packet_flits(bwd, q);
    check_flits({dir, " Read Response"}, q, e);
    foreach (wr.req.orig_data_byte_en[0][i])
      if (wr.req.orig_data_byte_en[0][i] && d[8*i +: 8] !== wr.req.orig_data[0][8*i +: 8])
        `uvm_error("TL_FLIT_TEST", $sformatf("%s: byte %0d read 0x%02h, written 0x%02h", dir, i, d[8*i +: 8], wr.req.orig_data[0][8*i +: 8]))
  endtask

  virtual task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    wait (m_cfg.upli_vif.upli_resetn === 1'b1);
    idle(300ns);
    write_read(0);
    write_read(1);
    #100ns;
    phase.drop_objection(this);
  endtask: run_phase

endclass: ualink_tl_flit_test

// ----------------------------------------------------------------------------
// ualink_tl_bidir_rand_test : random Writes and Reads A -> B and B -> A at the same
//   time, random VCs, with few TL credits, checked by both scoreboards. At the end
//   every TL credit must be back.   PASS = UVM_ERROR : 0
//
//   +NUM_TXNS=<n>        requests per direction (default 200)
//   +TL_MIN_CREDITS=1    only 1 CMD and 4 data credits per class, all Pool
//   Self-tests, these runs MUST FAIL:
//   +TL_CORRUPT_FLIT=<n> +TL_CORRUPT_BIT=<b>   inverts bit b of FLIT n of A -> B
//   +TL_DROP_FLIT=<n>                          loses FLIT n of A -> B
//   +TL_DROP_CREDIT=1                          TL-B does not return one CMD credit
// ----------------------------------------------------------------------------
class ualink_tl_bidir_rand_test extends ualink_tl_flit_test;

  `uvm_component_utils(ualink_tl_bidir_rand_test)

  int unsigned num_txns = 200;
  int unsigned min_credits = 0;

  function new(string name = "ualink_tl_bidir_rand_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void end_of_elaboration_phase(uvm_phase phase);
    ualink_tl_config c;
    super.end_of_elaboration_phase(phase);
    void'($value$plusargs("NUM_TXNS=%d", num_txns));
    void'($value$plusargs("TL_CORRUPT_FLIT=%d", m_env.tl_link_a2b.corrupt_flit));
    void'($value$plusargs("TL_CORRUPT_BIT=%d",  m_env.tl_link_a2b.corrupt_bit));
    void'($value$plusargs("TL_DROP_FLIT=%d",    m_env.tl_link_a2b.drop_flit));
    void'($value$plusargs("TL_MIN_CREDITS=%d", min_credits));
    void'($value$plusargs("TL_DROP_CREDIT=%d",  m_env.tl_env_b.tl_cfg.drop_returns));
    for (int i = 0; i < 2; i++) begin
      c = (i == 0) ? m_env.tl_env.tl_cfg : m_env.tl_env_b.tl_cfg;
      c.set_credits(`TL_CRD_POOL, 2, 4);
      c.set_credits(0, 1, 4);
      c.set_credits(1, 1, 4);
      c.credit_return_delay = $urandom_range(5);
      if (min_credits != 0) begin
        c.set_credits(`TL_CRD_POOL, 1, 4);
        c.set_credits(0, 0, 0);
        c.set_credits(1, 0, 0);
      end
    end
  endfunction

  virtual task one_direction(bit from_b);
    upli_sb_rand_seq seq;
    ualink_upli_orignator_transaction r;
    int unsigned got;
    seq = upli_sb_rand_seq::type_id::create("seq");
    seq.num_txns = num_txns;
    seq.rand_vc  = 1;
    seq.start(app_sequencer(from_b));
    for (got = 0; got < num_txns; got++) begin
      get_rsp(from_b, r);
      if (r == null) break;
    end
    `uvm_info("TL_FLIT_TEST", $sformatf("%0d of %0d responses back at %s", got, num_txns, from_b ? "B" : "A"), UVM_LOW)
  endtask

  virtual task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    wait (m_cfg.upli_vif.upli_resetn === 1'b1);
    fork
      one_direction(0);
      one_direction(1);
    join
    #500ns;
    if (!m_env.tl_env.tl_core.credit_mgr.all_credits_back())
      `uvm_error("TL_FLIT_TEST", {"TL-A did not get all its credits back: ", ualink_tl_credit_mgr::table_s(m_env.tl_env.tl_core.credit_mgr.avail)})
    if (!m_env.tl_env_b.tl_core.credit_mgr.all_credits_back())
      `uvm_error("TL_FLIT_TEST", {"TL-B did not get all its credits back: ", ualink_tl_credit_mgr::table_s(m_env.tl_env_b.tl_core.credit_mgr.avail)})
    phase.drop_objection(this);
  endtask: run_phase

endclass: ualink_tl_bidir_rand_test

`endif // UALINK_TL_FLIT_TESTS_SV
