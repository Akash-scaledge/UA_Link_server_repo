`ifndef UPLI_SPEC_RULES_TEST_SV
`define UPLI_SPEC_RULES_TEST_SV

// ----------------------------------------------------------------------------
// [spec-fix] upli_one_req_seq : one Request, every field chosen by the caller.
//   For commands with data (ReqCmd[5] = 1) num_beats random beats are sent, all
//   bytes enabled; a Write Message with null_data = 1 is given no data, so the
//   driver has to send num_beats beats of zeros. ReqAuthTag is always given a
//   value other than 0, which must not reach the link (cfg.auth_active = 0).
// ----------------------------------------------------------------------------
class upli_one_req_seq extends uvm_sequence #(ualink_upli_orignator_transaction);

  `uvm_object_utils(upli_one_req_seq)

  upli_reqcmd_e cmd = UPLI_CMD_READ;
  bit [`UPLI_MAX_REQ_ADDR_WIDTH-1:0] addr;
  int unsigned  num_dw    = 16;    // 1..64
  int unsigned  num_beats = 1;     // OrigData beats, 1..4 (not for Reads)
  bit [7:0]     meta      = 0;     // ReqMetaData: type of a Write Message
  bit [7:0]     attr      = 0;
  int unsigned  tag;
  bit           null_data = 0;

  function new(string name = "upli_one_req_seq");
    super.new(name);
  endfunction

  virtual task body();
    bit [`UPLI_MAX_ORIG_DATA_WIDTH-1:0] d;
    req = ualink_upli_orignator_transaction::type_id::create("req");
    start_item(req);
    req.req_vld       = 1;
    req.req_cmd       = cmd;
    req.req_addr      = addr;
    req.req_len       = num_dw - 1;
    req.req_tag       = tag;
    req.req_attr      = attr;
    req.req_meta_data = meta;
    req.req_pool      = 1;
    req.req_auth_tag  = {$urandom, $urandom} | 64'h1;
    if (cmd[5]) begin
      req.orig_data_vld  = 1;
      req.orig_data_pool = 1;
      req.req_num_beats  = num_beats - 1;
      if (!null_data)
        repeat (num_beats) begin
          for (int i = 0; i < `UPLI_MAX_ORIG_DATA_WIDTH / 32; i++) d[32*i +: 32] = $urandom;
          req.orig_data.push_back(d);
          req.orig_data_byte_en.push_back('1);
        end
    end
    finish_item(req);
  endtask: body

endclass: upli_one_req_seq

// ----------------------------------------------------------------------------
// [spec-fix] upli_link_rules_checker : passive check of one link, signals only
//   - ReqAuthTag, WrRspAuthTag and RdRspAuthTag are 0 in every clock after the
//     connection handshake (Authorization is not active in these tests)
//   - a Request with ReqCmd[5] = 1 has OrigData beat 0 in the same clock and
//     ReqNumBeats+1 contiguous beats, one in every turn of its port [ports]
//   For traffic on one port of the link.
// ----------------------------------------------------------------------------
class upli_link_rules_checker extends uvm_component;

  `uvm_component_utils(upli_link_rules_checker)

  virtual ualink_upli_orignator_interface vif;
  string       link_name = "?";
  int unsigned n_clocks, n_req, n_data, n_tag_bad;
  int          beats_left;
  int unsigned num_ports = 1;    // [ports] ports of the station
  int unsigned n_gap;            // clocks since the last beat

  function new(string name = "upli_link_rules_checker", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task run_phase(uvm_phase phase);
    wait (vif.upli_resetn === 1'b1);
    wait (vif.orig_clk_req === 1'b1 && vif.comp_clk_ack === 1'b1 &&
          vif.comp_clk_req === 1'b1 && vif.orig_clk_ack === 1'b1);
    forever begin
      @(vif.upli_orignator_mon_cb);
      n_clocks++;
      if (vif.upli_orignator_mon_cb.req_auth_tag !== 0 || vif.upli_orignator_mon_cb.wr_rsp_auth_tag !== 0 ||
          vif.upli_orignator_mon_cb.rd_rsp_auth_tag !== 0) begin
        n_tag_bad++;
        if (n_tag_bad == 1)
          `uvm_error("UPLI_RULES", $sformatf("Link %s at %0t: AuthTag not 0 (Req 0x%0h, WrRsp 0x%0h, RdRsp 0x%0h), but Authorization is not active",
                     link_name, $time, vif.upli_orignator_mon_cb.req_auth_tag,
                     vif.upli_orignator_mon_cb.wr_rsp_auth_tag, vif.upli_orignator_mon_cb.rd_rsp_auth_tag))
      end
      if (vif.upli_orignator_mon_cb.req_valid === 1'b1) begin
        n_req++;
        if (vif.upli_orignator_mon_cb.req_cmd[5]) begin
          if (beats_left != 0)
            `uvm_error("UPLI_RULES", $sformatf("Link %s at %0t: new Request with data while %0d beat(s) of the last one are missing", link_name, $time, beats_left))
          beats_left = vif.upli_orignator_mon_cb.req_num_beats + 1;
        end
      end
      if (vif.upli_orignator_mon_cb.orig_data_vld === 1'b1) begin
        n_data++;
        n_gap = 0;
        beats_left--;
        if (beats_left < 0 || (vif.upli_orignator_mon_cb.orig_data_last !== (beats_left == 0)))
          `uvm_error("UPLI_RULES", $sformatf("Link %s at %0t: OrigData beat with OrigDataLast = %b, but %0d beat(s) should follow",
                     link_name, $time, vif.upli_orignator_mon_cb.orig_data_last, beats_left))
      end
      else if (beats_left != 0 && n_gap + 1 < num_ports) n_gap++;   // turn of another port
      else if (beats_left != 0) begin
        `uvm_error("UPLI_RULES", $sformatf("Link %s at %0t: OrigDataVld = 0, but %0d data beat(s) are due", link_name, $time, beats_left))
        beats_left = 0;
      end
    end
  endtask: run_phase

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    if (n_req == 0) `uvm_error("UPLI_RULES", $sformatf("Link %s: no Request seen, nothing was checked", link_name))
    `uvm_info("UPLI_RULES", $sformatf("Link %s: %0d Request(s), %0d OrigData beat(s); AuthTag not 0 in %0d of %0d clocks",
              link_name, n_req, n_data, n_tag_bad, n_clocks), UVM_LOW)
  endfunction: report_phase

endclass: upli_link_rules_checker

// ----------------------------------------------------------------------------
// [spec-fix] upli_spec_rules_test : directed A -> B -> A requests, one at a time
//   1. A 256-byte Write, then Reads of that block with start addresses and
//      lengths whose number of RdRsp beats is given in the test, worked out by
//      hand from spec 2.8 (e.g. 8 bytes at address 60 = 2 beats).
//   2. AtomicR (1 beat, also at address 0x20 with 64 bytes: a double operand
//      atomic) and AtomicNR.
//   3. A Write Message of every type of spec table 2-7, and vendor defined ones
//      with 1..4 beats: right response channel, B's memory not touched. After
//      each one a Read must still get through.
//   The scoreboard checks data, tags and beats; upli_link_rules_checker checks the
//   AuthTags and OrigData beats on links A0 and B1.   PASS = UVM_ERROR : 0
// ----------------------------------------------------------------------------
class upli_spec_rules_test extends upli_p2p_test;

  `uvm_component_utils(upli_spec_rules_test)

  upli_link_rules_checker rules_a0;
  upli_link_rules_checker rules_b1;
  int unsigned next_tag = 1;
  bit [63:0]   blk = 64'h0000_5000_0000;   // 256-byte aligned

  function new(string name = "upli_spec_rules_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    rules_a0 = upli_link_rules_checker::type_id::create("rules_a0", this);
    rules_a0.link_name = "A0";
    rules_a0.num_ports = m_sys_cfg.num_ports();
    rules_a0.vif       = m_cfg.upli_vif.get_orignator_if(0);
    rules_b1 = upli_link_rules_checker::type_id::create("rules_b1", this);
    rules_b1.link_name = "B1";
    rules_b1.num_ports = m_sys_cfg.num_ports();
    rules_b1.vif       = m_cfg_b.upli_vif.get_orignator_if(1);
  endfunction

  // Sends one request and checks its response: rd_beats = RdRsp beats, 0 = WrRsp.
  virtual task one(upli_reqcmd_e cmd, bit [63:0] addr, int unsigned num_dw, int unsigned num_beats,
                   int unsigned rd_beats, bit [7:0] meta = 0, bit null_data = 0);
    upli_one_req_seq s;
    ualink_upli_orignator_transaction r;
    string what;
    s = upli_one_req_seq::type_id::create("s");
    s.cmd = cmd; s.addr = addr; s.num_dw = num_dw; s.num_beats = num_beats;
    s.meta = meta; s.null_data = null_data; s.tag = next_tag;
    s.attr = (cmd == UPLI_CMD_READ) ? 8'hFF : 8'h00;
    next_tag++;
    what = $sformatf("%s Tag=0x%0h Addr=0x%0h, %0d DW, ReqMetaData=0x%02h", cmd.name(), s.tag, addr, num_dw, meta);
    s.start(m_env.upli_env.upli_orignator_agent[0].orig_sequencer);
    fork begin
      fork
        a_rsp_fifo.get(r);
        #(timeout);
      join_any
      disable fork;
    end join
    if (r == null)
      `uvm_error("UPLI_RULES", $sformatf("%s: no response within %0t", what, timeout))
    else if (rd_beats == 0 && (!r.wr_rsp_vld || r.wr_rsp_tag != s.tag))
      `uvm_error("UPLI_RULES", $sformatf("%s: expected its WrRsp, got WrRsp=%0b Tag=0x%0h, RdRsp=%0b Tag=0x%0h",
                 what, r.wr_rsp_vld, r.wr_rsp_tag, r.rd_rsp_vld, r.rd_rsp_tag))
    else if (rd_beats != 0 && (!r.rd_rsp_vld || r.rd_rsp_tag != s.tag || r.rd_rsp_data.size() != rd_beats))
      `uvm_error("UPLI_RULES", $sformatf("%s: expected its RdRsp with %0d beat(s), got WrRsp=%0b, RdRsp=%0b Tag=0x%0h with %0d beat(s)",
                 what, rd_beats, r.wr_rsp_vld, r.rd_rsp_vld, r.rd_rsp_tag, r.rd_rsp_data.size()))
    else
      `uvm_info("UPLI_RULES", $sformatf("%s: %s", what,
                (rd_beats == 0) ? "WrRsp" : $sformatf("RdRsp with %0d beat(s)", rd_beats)), UVM_LOW)
  endtask

  virtual task message(bit [7:0] meta, int unsigned num_beats, int unsigned rd_beats, bit null_data);
    ualink_upli_mem_model mem = m_cfg_b.comp_cfg[0].mem;
    int unsigned stored = mem.num_bytes();
    int unsigned writes = mem.n_writes;
    // ReqAddr and ReqLen are reserved: they do not follow the number of beats
    one(UPLI_CMD_WRITE_MESSAGE, 0, 1, num_beats, rd_beats, meta, null_data);
    if (mem.num_bytes() != stored || mem.n_writes != writes)
      `uvm_error("UPLI_RULES", $sformatf("Write Message type 0x%02h changed B's memory", meta))
    one(UPLI_CMD_READ, blk, 16, 0, 1);
  endtask

  virtual task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    wait (m_cfg.upli_vif.upli_resetn === 1'b1);

    // 1. Reads:      start        DW  -   RdRsp beats
    one(UPLI_CMD_WRITE, blk,       64, 4, 0);
    one(UPLI_CMD_READ,  blk,       16, 0, 1);
    one(UPLI_CMD_READ,  blk + 4,   16, 0, 2);
    one(UPLI_CMD_READ,  blk + 60,   1, 0, 1);
    one(UPLI_CMD_READ,  blk + 60,   2, 0, 2);
    one(UPLI_CMD_READ,  blk + 56,   4, 0, 2);   // spec figure 2-13
    one(UPLI_CMD_READ,  blk + 60,  17, 0, 2);
    one(UPLI_CMD_READ,  blk + 60,  18, 0, 3);
    one(UPLI_CMD_READ,  blk + 32,  48, 0, 4);
    one(UPLI_CMD_READ,  blk + 64,  33, 0, 3);
    one(UPLI_CMD_READ,  blk + 252,  1, 0, 1);
    one(UPLI_CMD_READ,  blk,       64, 0, 4);

    // 2. Atomics
    one(UPLI_CMD_ATOMIC_RETURN,    blk + 8,  2,  1, 1);
    one(UPLI_CMD_ATOMIC_RETURN,    blk + 32, 16, 1, 1);
    one(UPLI_CMD_ATOMIC_NO_RETURN, blk + 8,  2,  1, 0);

    // 3. Write Messages: type, beats, RdRsp beats (0 = WrRsp), no data given
    message(8'h00, 1, 0, 1);   // NOP
    message(8'h01, 1, 0, 1);   // KeyRollMsg.ReqChannel
    message(8'h02, 1, 1, 1);   // KeyRollMsg.RdRspChannel
    message(8'h03, 1, 0, 1);   // KeyRollMsg.WrRspChannel
    for (int n = 1; n <= 4; n++) message(8'hF0 + n, n, 0, 0);   // vendor defined

    #200ns;
    phase.drop_objection(this);
  endtask: run_phase

endclass: upli_spec_rules_test

// ----------------------------------------------------------------------------
// [spec-fix] upli_vc_credit_test : VC credits on all four channels
//   Traffic of upli_sb_rand_test with a random VC and a random kind of credit
//   per request, and half of the Reads at any DW address. Credits released:
//     link B1, responses : VC credits only, no Pool credit
//     link A0, responses : both kinds, so few that a RdRsp of 4 beats has to mix
//                          them; WrRsp on VC 2 and 3 only have the Pool credit
//     Request, OrigData  : both kinds, on both links
//   upli_credit_init_checker checks on both links that every beat has a credit of
//   the kind it names and that this credit comes back.   PASS = UVM_ERROR : 0
//
//   +NUM_TXNS=<n>   number of requests (default 64)
// ----------------------------------------------------------------------------
class upli_vc_credit_test extends upli_credit_init_test;

  `uvm_component_utils(upli_vc_credit_test)

  function new(string name = "upli_vc_credit_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    rand_pool = 1;
    dw_rd_pct = 50;
    m_tl_cfg.comp_cfg[0].max_number_of_pool_request_cmd_credit[0] = 2;
    m_tl_cfg.comp_cfg[0].max_number_of_pool_orig_data_credit[0]   = 4;
    m_cfg_b.comp_cfg[0].max_number_of_pool_request_cmd_credit[0]  = 2;
    m_cfg_b.comp_cfg[0].max_number_of_pool_orig_data_credit[0]    = 4;
    m_cfg.orig_cfg[0].max_number_of_pool_wr_rsp_credit[0]         = 1;
    m_cfg.orig_cfg[0].max_number_of_pool_rd_rsp_credit[0]         = 2;
    m_tl_cfg_b.orig_cfg[0].max_number_of_pool_wr_rsp_credit[0]    = 0;
    m_tl_cfg_b.orig_cfg[0].max_number_of_pool_rd_rsp_credit[0]    = 0;
    for (int v = 0; v < 4; v++) begin
      m_tl_cfg.comp_cfg[0].max_number_of_vc_request_cmd_credit[0][v] = 1;
      m_tl_cfg.comp_cfg[0].max_number_of_vc_orig_data_credit[0][v]   = 4;
      m_cfg_b.comp_cfg[0].max_number_of_vc_request_cmd_credit[0][v]  = 1;
      m_cfg_b.comp_cfg[0].max_number_of_vc_orig_data_credit[0][v]    = 4;
      m_cfg.orig_cfg[0].max_number_of_vc_wr_rsp_credit[0][v]         = (v < 2) ? 1 : 0;
      m_cfg.orig_cfg[0].max_number_of_vc_rd_rsp_credit[0][v]         = 2;
      m_tl_cfg_b.orig_cfg[0].max_number_of_vc_wr_rsp_credit[0][v]    = 1;
      m_tl_cfg_b.orig_cfg[0].max_number_of_vc_rd_rsp_credit[0][v]    = 4;
    end
  endfunction

  // [tl-flit] A TL FLIT does not carry the kind of UPLI credit, so the TLs choose it
  virtual function void end_of_elaboration_phase(uvm_phase phase);
    super.end_of_elaboration_phase(phase);
    m_env.tl_env.tl_cfg.upli_credit_kind   = TL_UPLI_ALTERNATE;
    m_env.tl_env_b.tl_cfg.upli_credit_kind = TL_UPLI_ALTERNATE;
  endfunction

  // Both kinds must really have been used, on B1 only VC credits for responses.
  protected function void check_kinds(upli_credit_init_checker chk, bit rsp_vc_only);
    int unsigned n_vc, n_pool;
    for (int c = 0; c < 4; c++) begin
      n_vc   = 0;
      n_pool = 0;
      for (int k = 0; k < 4; k++) begin
        n_vc   += chk.used[c][0][k];
        n_pool += chk.used[c][0][k+4];
      end
      `uvm_info("UPLI_VC_CREDIT", $sformatf("Link %s %-8s: %0d beat(s) on VC credits, %0d on Pool credits",
                chk.link_name, chk.ch_name[c], n_vc, n_pool), UVM_LOW)
      if (n_vc == 0 || (n_pool == 0) != (rsp_vc_only && c >= 2))
        `uvm_error("UPLI_VC_CREDIT", $sformatf("Link %s %s: %0d beat(s) on VC credits and %0d on Pool credits is not what this test is set up for",
                   chk.link_name, chk.ch_name[c], n_vc, n_pool))
    end
  endfunction

  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    check_kinds(chk_a0, 0);
    check_kinds(chk_b1, 1);
  endfunction: check_phase

endclass: upli_vc_credit_test

`endif // UPLI_SPEC_RULES_TEST_SV
