`ifndef UALINK_TL_UNIT_TESTS_SV
`define UALINK_TL_UNIT_TESTS_SV

// ============================================================================
// Unit tests of the TL blocks, without UPLI agents. PASS = UVM_ERROR : 0
//   ualink_tl_control_codec_test   fields <-> bits, against spec tables 5-29/30/38
//   ualink_tl_data_codec_test      half-flits, byte enable placement, poison
//   ualink_tl_rx_unpack_test       hand-made FLITs, legal and illegal
//   ualink_tl_adapter_test         UPLI -> TL-A -> FLITs -> TL-B -> UPLI, all fields
//   ualink_tl_flow_control_test    credits: limits, kinds, return, errors, soak
// ============================================================================

// Turns the UVM_ERRORs a test provokes on purpose into UVM_INFO and counts them.
class ualink_tl_err_catcher extends uvm_report_catcher;
  bit enable;
  int n;
  function new(string name = "ualink_tl_err_catcher");
    super.new(name);
  endfunction
  virtual function action_e catch();
    if (enable && get_severity() == UVM_ERROR && (get_id() inside {"TL_RX", "TL_FC", "TL_LINK", "TL_ADAPTER"})) begin
      n++;
      set_severity(UVM_INFO);
      set_action(UVM_DISPLAY);
    end
    return THROW;
  endfunction
endclass

// ----------------------------------------------------------------------------
class ualink_tl_unit_test_base extends uvm_test;

  `uvm_component_utils(ualink_tl_unit_test_base)

  ualink_tl_err_catcher catcher;
  int unsigned n_checks;

  function new(string name = "ualink_tl_unit_test_base", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    catcher = new("catcher");
    uvm_report_cb::add(null, catcher);
  endfunction

  function void ck(bit ok, string what);
    n_checks++;
    if (!ok) `uvm_error("TL_UNIT", {"FAILED: ", what})
  endfunction

  function void expect_errors();
    catcher.n      = 0;
    catcher.enable = 1;
  endfunction

  function void end_errors(int n, string what);
    catcher.enable = 0;
    ck(catcher.n == n, $sformatf("%s: %0d error(s) reported, expected %0d", what, catcher.n, n));
  endfunction

  function bit [511:0] rand512();
    for (int i = 0; i < 16; i++) rand512[32*i +: 32] = $urandom;
  endfunction

  // random request (cmd < 0: any) or response, all fields legal
  function ualink_tl_packet rand_req(int cmd = -1, int nb = 0);
    ualink_tl_packet p = ualink_tl_packet::type_id::create("p");
    logic [5:0] cmds[6] = '{TL_RD, TL_WR, TL_WR_FULL, TL_UPLI_WR_MSG, TL_ATOMIC_R, TL_ATOMIC_NR};
    bit [511:0] r = rand512();
    p.kind = TL_PKT_REQ;
    p.req  = r[127:0];
    p.req.ftype = 1;
    p.req.cload = 0;
    p.req.cway  = 0;
    p.req.cmd   = (cmd < 0) ? cmds[$urandom_range(5)] : cmd;
    if (nb == 0) nb = $urandom_range(1, 4);
    if (p.req.cmd inside {TL_ATOMIC_R, TL_ATOMIC_NR}) nb = 1;
    p.req.numbeats = nb - 1;
    repeat (p.data_beats()) begin
      p.data.push_back(rand512());
      if (p.req.cmd == TL_WR_FULL) p.be.push_back('1);
      else                         p.be.push_back({$urandom, $urandom});
    end
    return p;
  endfunction

  function ualink_tl_packet rand_rsp(int rd = -1, int nb = 0);
    ualink_tl_packet p = ualink_tl_packet::type_id::create("p");
    bit [511:0] r = rand512();
    p.kind = TL_PKT_RSP;
    p.rsp  = r[63:0];
    p.rsp.ftype = 2;
    p.rsp.spare = 0;
    if (rd >= 0) p.rsp.rd_wr = rd;
    if (p.rsp.rd_wr) begin
      if (nb > 0) p.rsp.len = nb - 1;
      p.rsp.offset = 0;
      p.rsp.last   = 1;
    end
    else begin
      p.rsp.len = 0;  p.rsp.offset = 0;  p.rsp.last = 0;
    end
    repeat (p.data_beats()) p.data.push_back(rand512());
    return p;
  endfunction

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    if (n_checks == 0) `uvm_error("TL_UNIT", "nothing was checked")
    `uvm_info("TL_UNIT", $sformatf("%0d checks done", n_checks), UVM_LOW)
  endfunction

endclass: ualink_tl_unit_test_base

// ----------------------------------------------------------------------------
class ualink_tl_control_codec_test extends ualink_tl_unit_test_base;

  `uvm_component_utils(ualink_tl_control_codec_test)

  function new(string name = "ualink_tl_control_codec_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual task run_phase(uvm_phase phase);
    ualink_tl_packet   p;
    uncompressed_req_e q;
    uncompressed_rsp_e s;
    tl_fc_field_t      f;
    logic [127:0]      g;
    logic [63:0]       h;
    phase.raise_objection(this);

    // The bit positions below are typed in from the spec tables, not from the structs.
    repeat (500) begin
      p = rand_req();
      g = 'x;
      g[127:124] = 4'h1;          g[123:118] = p.req.cmd;       g[117:116] = p.req.vchan;
      g[115:114] = p.req.asi;     g[113:103] = p.req.tag;       g[102]     = p.req.pool;
      g[101:94]  = p.req.attr;    g[93:88]   = p.req.len;       g[87:80]   = p.req.metadata;
      g[79:25]   = p.req.addr;    g[24:15]   = p.req.srcaccid;  g[14:5]    = p.req.dstaccid;
      g[4]       = 1'b0;          g[3:2]     = 2'b0;            g[1:0]     = p.req.numbeats;
      ck(ualink_tl_control_codec::encode_req(p.req) === g, {"encode ", p.convert2string()});
      ck(ualink_tl_control_codec::decode_req(g, q) == "" && q === p.req, {"decode ", p.convert2string()});

      p = rand_rsp();
      h = 'x;
      h[63:60] = 4'h2;            h[59:58] = p.rsp.vchan;       h[57:47] = p.rsp.tag;
      h[46]    = p.rsp.pool;      h[45:44] = p.rsp.len;         h[43:42] = p.rsp.offset;
      h[41:38] = p.rsp.status;    h[37]    = p.rsp.rd_wr;       h[36]    = p.rsp.last;
      h[35:26] = p.rsp.srcaccid;  h[25:16] = p.rsp.dstaccid;    h[15:0]  = 16'b0;
      ck(ualink_tl_control_codec::encode_rsp(p.rsp) === h, {"encode ", p.convert2string()});
      ck(ualink_tl_control_codec::decode_rsp(h, s) == "" && s === p.rsp, {"decode ", p.convert2string()});
    end

    // Read of 64 bytes at 0x1000, tag 5: worked out by hand
    q = '0;  q.cmd = TL_RD;  q.tag = 5;  q.addr = 'h1000 >> 2;  q.len = 15;  q.pool = 1;
    ck(ualink_tl_control_codec::encode_req(q) === ((128'h1 << 124) | (128'h03 << 118) | (128'h5 << 103) | (128'h1 << 102) |
                                                     (128'hF << 88) | (128'h400 << 25)), "Read 0x1000 golden value");

    // Flow Control field: 3 pool request credits, 2 response credits of VC 1, ...
    f = {4'h0, 6'b0_00_011, 6'b1_01_010, 8'b0_00_10000, 8'b1_11_11111};
    ck(f === 32'h00EA_10FF, $sformatf("Flow Control field is 0x%08h", f));
    ck(f.req_cmd == 6'h03 && f.rsp_cmd == 6'h2A && f.req_data == 8'h10 && f.rsp_data == 8'hFF, "Flow Control positions");
    ck(ualink_tl_control_codec::encode_msg(8'h01) === 256'h1, "Initial Credit Release Complete");

    // illegal fields must be refused
    g = ualink_tl_control_codec::encode_req(q);
    ck(ualink_tl_control_codec::decode_req({4'h2, g[123:0]}, q) != "", "request with FTYPE 2 accepted");
    ck(ualink_tl_control_codec::decode_req({4'h1, 6'h08, g[117:0]}, q) != "", "vendor command accepted");
    ck(ualink_tl_control_codec::decode_req({4'h1, 6'h30, g[117:2], 2'd1}, q) != "", "Atomic with 2 beats accepted");
    g[50] = 1'bx;
    ck(ualink_tl_control_codec::decode_req(g, q) != "", "request with X accepted");
    ck(ualink_tl_control_codec::decode_rsp({4'h1, 60'h0}, s) != "", "response with FTYPE 1 accepted");
    ck(ualink_tl_control_codec::decode_rsp(64'h2000_1000_0000_0000, s) != "", "WrRsp with LEN 1 accepted");
    phase.drop_objection(this);
  endtask

endclass: ualink_tl_control_codec_test

// ----------------------------------------------------------------------------
class ualink_tl_data_codec_test extends ualink_tl_unit_test_base;

  `uvm_component_utils(ualink_tl_data_codec_test)

  function new(string name = "ualink_tl_data_codec_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  function void halves_are(ualink_tl_packet p, int n, string what);
    tl_half_flit_t h[];
    bit m[];
    ualink_tl_data_codec::split(p, h, m);
    ck(h.size() == n && p.num_data_halves() == n, $sformatf("%s: %0d data half-flits, expected %0d", what, h.size(), n));
  endfunction

  virtual task run_phase(uvm_phase phase);
    ualink_tl_packet p, q;
    tl_half_flit_t   h[], hq[$];
    bit              m[], mq[$];
    logic [255:0]    be;
    string           err;
    phase.raise_objection(this);

    // spec 5.1.1: number of data half-flits per command and beats
    for (int n = 1; n <= 4; n++) begin
      halves_are(rand_req(TL_WR, n),          2*n + 1, "Write");
      halves_are(rand_req(TL_WR_FULL, n),     2*n,     "WriteFull");
      halves_are(rand_req(TL_UPLI_WR_MSG, n), 2*n + 1, "UPLI Write Message");
      halves_are(rand_req(TL_RD, n),          0,       "Read");
      halves_are(rand_rsp(1, n),              2*n,     "RdRsp");
    end
    halves_are(rand_rsp(0), 0, "WrRsp");
    halves_are(rand_req(TL_ATOMIC_R), 3, "AtomicR");
    halves_are(rand_req(TL_ATOMIC_NR), 3, "AtomicNR");

    // byte enable of the byte at address a is bit a[7:0] of the byte enable half
    for (int start = 0; start < 4; start++)
      for (int n = 1; n <= 4 - start; n++) begin
        p = rand_req(TL_WR, n);
        p.req.addr[5:0] = {2'(start), 4'b0};       // ReqAddr[7:6] = start
        be = '0;
        for (int b = 0; b < n; b++)
          for (int i = 0; i < 64; i++) be[(64*start + 64*b + i) % 256] = p.be[b][i];
        ualink_tl_data_codec::split(p, h, m);
        ck(h[2*n] === be, $sformatf("byte enables of %0d beat(s) at offset %0d", n, 64*start));
        for (int b = 0; b < n; b++)
          ck(h[2*b] === p.data[b][255:0] && h[2*b+1] === p.data[b][511:256], "order of the data halves");
      end
    // the example in the README: AtomicR of 8 bytes at offset 128+8
    p = rand_req(TL_ATOMIC_R);
    p.req.addr[5:0] = 'h88 >> 2;
    p.be[0] = 64'h0000_0000_0000_FF00;
    ualink_tl_data_codec::split(p, h, m);
    ck(h[2] === (256'hFF << 136), "Atomic at offset 136: byte enables are not bits 136..143");

    // round trip, with poison
    repeat (500) begin
      p = ($urandom_range(1)) ? rand_req() : rand_rsp();
      p.poison = $urandom & ((1 << p.data_beats()) - 1);
      ualink_tl_data_codec::split(p, h, m);
      hq.delete();  mq.delete();
      foreach (h[i]) begin hq.push_back(h[i]); mq.push_back(m[i]); end
      for (int b = 0; b < p.data_beats(); b++)
        ck(m[2*b] == p.poison[b] && m[2*b+1] == p.poison[b] &&
              (!p.poison[b] || (h[2*b][7:0] == 8'h20 && h[2*b+1][7:0] == 8'h20)), "poisoned beat");
      q = ualink_tl_packet::type_id::create("q");
      q.kind = p.kind;  q.req = p.req;  q.rsp = p.rsp;
      err = ualink_tl_data_codec::join_halves(q, hq, mq);
      for (int b = 0; b < p.data_beats(); b++)      // the bytes of a poisoned beat are not kept
        if (p.poison[b] && b < q.data.size()) q.data[b] = p.data[b];
      ck(err == "" && p.compare(q), {"round trip of ", p.convert2string(), ": ", err});
    end
    // illegal
    p = rand_req(TL_WR, 1);
    ualink_tl_data_codec::split(p, h, m);
    hq = '{h[0], h[1], h[2]};
    mq = '{1, 0, 0};
    ck(ualink_tl_data_codec::join_halves(p, hq, mq) != "", "half a poisoned beat accepted");
    mq = '{0, 0, 1};
    ck(ualink_tl_data_codec::join_halves(p, hq, mq) != "", "poisoned byte enables accepted");
    void'(hq.pop_back());  void'(mq.pop_back());
    ck(ualink_tl_data_codec::join_halves(p, hq, mq) != "", "missing half accepted");
    phase.drop_objection(this);
  endtask

endclass: ualink_tl_data_codec_test

// ----------------------------------------------------------------------------
// FLITs made by hand. They also use what our TX never sends but a peer may: several
// fields in one control half-flit and new control in the lower half before the
// swapped last data half.
// ----------------------------------------------------------------------------
class ualink_tl_rx_unpack_test extends ualink_tl_unit_test_base;

  `uvm_component_utils(ualink_tl_rx_unpack_test)

  ualink_tl_rx_flit_transactor rx;
  uvm_tlm_analysis_fifo #(ualink_tl_packet) got;

  function new(string name = "ualink_tl_rx_unpack_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    rx  = ualink_tl_rx_flit_transactor::type_id::create("rx", this);
    got = new("got", this);
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    rx.pkt_ap.connect(got.analysis_export);
  endfunction

  function void flit(logic [255:0] up, logic [255:0] lo, bit m1 = 0, bit m0 = 0);
    ualink_tl_transaction t = ualink_tl_transaction::type_id::create("t");
    t.data_64B    = new[1];
    t.data_64B[0] = {up, lo};
    t.msg_ind     = {m1, m0};
    rx.write(t);
  endfunction

  function logic [127:0] fq(ualink_tl_packet p);
    return ualink_tl_control_codec::encode_req(p.req);
  endfunction
  function logic [63:0] fr(ualink_tl_packet p);
    return ualink_tl_control_codec::encode_rsp(p.rsp);
  endfunction

  // next packet out of the receiver must be p
  function void expect_pkt(ualink_tl_packet p, string what);
    ualink_tl_packet g;
    if (!got.try_get(g)) begin
      ck(0, {what, ": packet missing: ", p.convert2string()});
      return;
    end
    for (int b = 0; b < p.data.size(); b++) if (p.poison[b] && b < g.data.size()) g.data[b] = p.data[b];
    ck(p.compare(g), {what, ": got ", g.convert2string(), ", expected ", p.convert2string()});
  endfunction

  function void expect_none(string what);
    ualink_tl_packet g;
    ck(!got.try_get(g), {what, ": a packet came out"});
  endfunction

  // one illegal FLIT: one error, then nothing gets through until reset
  function void bad_flit(string what, logic [255:0] up, logic [255:0] lo, bit m1 = 0, bit m0 = 0);
    ualink_tl_packet ok = rand_req(TL_RD);
    expect_errors();
    flit(up, lo, m1, m0);
    flit('0, {128'b0, fq(ok)});
    end_errors(1, what);
    ck(rx.is_stopped(), {what, ": receiver not stopped"});
    expect_none(what);
    rx.reset();
    flit('0, {128'b0, fq(ok)});
    expect_pkt(ok, {what, ": after reset"});
  endfunction

  virtual task run_phase(uvm_phase phase);
    ualink_tl_packet a, b, c, d;
    tl_half_flit_t   ha[], hb[];
    bit              ma[], mb[];
    logic [255:0]    nop = '0, psn, up;
    phase.raise_objection(this);

    // requests and responses without data, in every legal place, lowest sector first
    a = rand_req(TL_RD);  b = rand_req(TL_RD);
    flit(nop, {fq(b), fq(a)});
    expect_pkt(a, "two Reads");  expect_pkt(b, "two Reads");
    a = rand_rsp(0);  b = rand_rsp(0);  c = rand_rsp(0);  d = rand_rsp(0);
    flit(nop, {fr(d), fr(c), fr(b), fr(a)});
    expect_pkt(a, "four WrRsp");  expect_pkt(b, "four WrRsp");  expect_pkt(c, "four WrRsp");  expect_pkt(d, "four WrRsp");
    a = rand_req(TL_RD);
    flit(nop, {fq(a), 32'h0041_0101, 32'b0, fr(b)});
    expect_pkt(b, "WrRsp, credits and Read");  expect_pkt(a, "WrRsp, credits and Read");

    // 256-byte WriteFull with corrupt second beat: spec table 5-13
    a = rand_req(TL_WR_FULL, 4);  a.poison = 4'b0010;
    ualink_tl_data_codec::split(a, ha, ma);
    flit(ha[0], {fq(a), 128'b0});
    flit(ha[2], ha[1], 1, 0);
    flit(ha[4], ha[3], 0, 1);
    flit(ha[6], ha[5]);
    expect_none("table 5-13 before the last half");
    b = rand_req(TL_RD);
    flit(ha[7], {fq(b), 96'b0, 32'h0041_0101});     // the lower half is the next control
    expect_pkt(a, "table 5-13");  expect_pkt(b, "table 5-13, Read in the same FLIT");

    // Write, then Atomic with poisoned operands in one control half: spec table 5-14
    a = rand_req(TL_WR, 1);  b = rand_req(TL_ATOMIC_R);  b.poison = 4'b0001;
    ualink_tl_data_codec::split(a, ha, ma);
    ualink_tl_data_codec::split(b, hb, mb);
    flit(ha[0], {fq(b), fq(a)});
    flit(ha[2], ha[1]);
    expect_pkt(a, "table 5-14 Write");
    flit(hb[1], hb[0], 1, 1);
    flit(hb[2], nop);
    expect_pkt(b, "table 5-14 Atomic");
    ck(rx.halves_owed() == 0, "table 5-14: data still owed");

    // Write Response between data: swapped last half, then control with data of its own
    a = rand_rsp(1, 1);  b = rand_req(TL_WR, 2);
    ualink_tl_data_codec::split(a, ha, ma);
    ualink_tl_data_codec::split(b, hb, mb);
    flit(ha[0], {192'b0, fr(a)});
    flit(ha[1], {128'b0, fq(b)});
    expect_pkt(a, "RdRsp of one beat");
    flit(hb[1], hb[0]);
    flit(hb[3], hb[2]);
    flit(hb[4], nop);
    expect_pkt(b, "Write after a swapped half");

    // a message only delays the data
    a = rand_req(TL_WR, 1);
    ualink_tl_data_codec::split(a, ha, ma);
    flit(ha[0], {128'b0, fq(a)});
    flit(ha[1], 256'h0, 0, 1);              // NOP message in the lower half
    flit(ha[2], 256'h0, 0, 1);
    expect_pkt(a, "Write delayed by messages");

    // illegal FLITs
    a  = rand_req(TL_RD);
    b  = rand_req(TL_WR, 1);
    up = {8{32'hDEAD_BEEF}};
    psn = ualink_tl_control_codec::encode_msg(8'h20);
    bad_flit("upper half not NOP",         up,  {128'b0, fq(a)});
    bad_flit("request in sectors 5-2",     nop, {64'b0, fq(a), 64'b0});
    bad_flit("response in sectors 2-1",    nop, {160'b0, fr(rand_rsp(0)), 32'b0});
    bad_flit("compressed request",         nop, {128'b0, 128'h3 << 124});
    bad_flit("field type 9",               nop, {224'b0, 32'h9000_0000});
    bad_flit("vendor command",             nop, {128'b0, (128'h1 << 124) | (128'h08 << 118)});
    bad_flit("same credits twice",         nop, {192'b0, 32'h0040_0000, 32'h0080_0000});
    bad_flit("poison without data due",    nop, psn, 0, 1);
    bad_flit("unknown message",            nop, 256'h55, 0, 1);
    // the same class twice is legal for different VCs / Pool
    flit(nop, {160'b0, 32'h0840_0000, 32'h0A40_0000, 32'h0040_0000});
    ck(!rx.is_stopped(), "credits of Pool, VC 0 and VC 1 in one half-flit refused");
    rx.reset();

    // only one half of a beat poisoned; error comes with the second half
    ualink_tl_data_codec::split(b, hb, mb);
    expect_errors();
    flit(psn, {128'b0, fq(b)}, 1, 0);
    flit(hb[2], hb[1]);
    end_errors(1, "half a beat poisoned");
    expect_none("half a beat poisoned");
    rx.reset();

    // reset in the middle of a packet
    flit(hb[0], {128'b0, fq(b)});
    rx.reset();
    flit(nop, {128'b0, fq(a)});
    expect_pkt(a, "after a reset in the middle of a Write");
    phase.drop_objection(this);
  endtask

endclass: ualink_tl_rx_unpack_test

// ----------------------------------------------------------------------------
// two TLs back to back over two links
// ----------------------------------------------------------------------------
class ualink_tl_pair_test_base extends ualink_tl_unit_test_base;

  `uvm_component_utils(ualink_tl_pair_test_base)

  virtual ualink_upli_interface           vif;
  virtual ualink_upli_orignator_interface clk_vif;
  ualink_tl_core core_a, core_b;
  ualink_tl_link link_ab, link_ba;
  uvm_tlm_analysis_fifo #(ualink_tl_packet) at_b, at_a;     // packets out of the receivers

  function new(string name = "ualink_tl_pair_test_base", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual ualink_upli_interface)::get(this, "", "upli_vif", vif))
      `uvm_fatal(get_full_name(), "upli_vif not found in uvm_config_db")
    clk_vif = vif.get_orignator_if(0);
    core_a  = ualink_tl_core::type_id::create("core_a", this);
    core_b  = ualink_tl_core::type_id::create("core_b", this);
    core_a.cfg = ualink_tl_config::type_id::create("cfg_a");
    core_b.cfg = ualink_tl_config::type_id::create("cfg_b");
    link_ab = ualink_tl_link::type_id::create("link_ab", this);
    link_ba = ualink_tl_link::type_id::create("link_ba", this);
    link_ab.file_name = "tl_from_A.log";
    link_ba.file_name = "tl_from_B.log";
    core_a.vif = vif;  core_b.vif = vif;  link_ab.vif = vif;  link_ba.vif = vif;
    at_a = new("at_a", this);
    at_b = new("at_b", this);
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    core_a.tx_transactor.flit_ap.connect(link_ab.flit_export);
    link_ab.flit_ap.connect(core_b.rx_transactor.flit_export);
    core_b.tx_transactor.flit_ap.connect(link_ba.flit_export);
    link_ba.flit_ap.connect(core_a.rx_transactor.flit_export);
    core_a.rx_transactor.pkt_ap.connect(at_a.analysis_export);
    core_b.rx_transactor.pkt_ap.connect(at_b.analysis_export);
  endfunction

  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    link_ab.check_direction(core_a, core_b, link_ba);
    link_ba.check_direction(core_b, core_a, link_ab);
  endfunction

  task clocks(int n);
    repeat (n) @(clk_vif.upli_orignator_mon_cb);
  endtask

  // both TLs and the links start again, as after a link reset
  function void reset_all();
    core_a.do_reset();  core_b.do_reset();
    link_ab.reset();    link_ba.reset();
    at_a.flush();       at_b.flush();
  endfunction

  task wait_ready();
    wait (vif.upli_resetn === 1'b1);
    for (int i = 0; i < 100; i++) begin
      if (core_a.credit_mgr.peer_init_done && core_b.credit_mgr.peer_init_done) return;
      clocks(1);
    end
    ck(0, "initial credit release not complete after 100 clocks");
  endtask

endclass: ualink_tl_pair_test_base

// ----------------------------------------------------------------------------
class ualink_tl_adapter_test extends ualink_tl_pair_test_base;

  `uvm_component_utils(ualink_tl_adapter_test)

  ualink_tl_tx_adapter tx_ad;      // at A
  ualink_tl_rx_adapter rx_ad;      // at B
  uvm_tlm_analysis_fifo #(ualink_upli_completer_transaction) req_out;
  uvm_tlm_analysis_fifo #(ualink_upli_orignator_transaction) rsp_out;
  upli_reqcmd_e cmds[6] = '{UPLI_CMD_READ, UPLI_CMD_WRITE, UPLI_CMD_WRITE_FULL, UPLI_CMD_WRITE_MESSAGE,
                            UPLI_CMD_ATOMIC_RETURN, UPLI_CMD_ATOMIC_NO_RETURN};

  function new(string name = "ualink_tl_adapter_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    tx_ad = ualink_tl_tx_adapter::type_id::create("tx_ad", this);
    rx_ad = ualink_tl_rx_adapter::type_id::create("rx_ad", this);
    tx_ad.core = core_a;
    rx_ad.core = core_b;
    req_out = new("req_out", this);
    rsp_out = new("rsp_out", this);
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    core_b.rx_transactor.pkt_ap.connect(rx_ad.pkt_export);
    rx_ad.req_ap.connect(req_out.analysis_export);
    rx_ad.rsp_ap.connect(rsp_out.analysis_export);
  endfunction

  function bit same_beat(bit [511:0] x, bit [511:0] y, bit poisoned);
    return poisoned || x == y;
  endfunction

  virtual task one_req(upli_reqcmd_e cmd);
    ualink_upli_completer_transaction t, r;
    ualink_upli_orignator_transaction seen;
    bit [511:0] rnd = rand512();
    int nb = cmd[5] ? $urandom_range(1, 4) : 0;
    bit ok;
    if (cmd inside {UPLI_CMD_ATOMIC_RETURN, UPLI_CMD_ATOMIC_NO_RETURN}) nb = 1;
    t = ualink_upli_completer_transaction::type_id::create("t");
    t.req_vld = 1;                       t.req_cmd = cmd;
    t.req_vc  = rnd[1:0];                t.req_asi = rnd[3:2];
    t.req_tag = rnd[14:4];               t.req_attr = rnd[23:16];
    t.req_len = rnd[29:24];              t.req_meta_data = rnd[39:32];
    t.req_addr = {rnd[118:64], 2'b00};   t.req_src_phys_acc_id = rnd[137:128];
    t.req_dst_phys_acc_id = rnd[169:160];
    t.req_num_beats = (nb == 0) ? rnd[171:170] : nb - 1;
    if (nb > 0) begin
      t.orig_data_vld      = 1;
      t.orig_data_beat_err = $urandom & ((1 << nb) - 1);
      t.orig_data_error    = (t.orig_data_beat_err != 0);
    end
    repeat (nb) begin
      t.orig_data.push_back(rand512());
      if (cmd == UPLI_CMD_WRITE_FULL) t.orig_data_byte_en.push_back('1);
      else                            t.orig_data_byte_en.push_back({$urandom, $urandom});
    end
    tx_ad.write_tl_upli_req(t);
    for (int i = 0; i < 50 && !req_out.try_get(r); i++) clocks(1);
    ck(r != null, {"request lost: ", cmd.name()});
    if (r == null) return;
    ok = r.req_vld && r.req_cmd == t.req_cmd && r.req_vc == t.req_vc && r.req_asi == t.req_asi &&
         r.req_tag == t.req_tag && r.req_attr == t.req_attr && r.req_len == t.req_len &&
         r.req_meta_data == t.req_meta_data && r.req_addr == t.req_addr &&
         r.req_src_phys_acc_id == t.req_src_phys_acc_id && r.req_dst_phys_acc_id == t.req_dst_phys_acc_id &&
         r.req_num_beats == t.req_num_beats && r.orig_data_vld == (nb > 0) && r.orig_data.size() == nb &&
         r.orig_data_byte_en.size() == nb && r.orig_data_beat_err == t.orig_data_beat_err;
    ck(ok, {"request fields changed: ", cmd.name(), "\n", t.sprint(), r.sprint()});
    if (ok) foreach (t.orig_data[b])
      ck(same_beat(t.orig_data[b], r.orig_data[b], t.orig_data_beat_err[b]) &&
            t.orig_data_byte_en[b] == r.orig_data_byte_en[b], $sformatf("%s: beat %0d changed", cmd.name(), b));
    // the credits must stay with B until the Request is seen on UPLI
    clocks(5);
    ck(!core_a.credit_mgr.all_credits_back(), "request credits returned before it was out on UPLI");
    seen = ualink_upli_orignator_transaction::type_id::create("seen");
    seen.req_vld = 1;  seen.req_cmd = cmd;
    seen.orig_data_vld = (nb > 0);  seen.orig_data_last = (nb > 0);
    rx_ad.write_tl_orig_mon(seen);
    clocks(5);
    ck(core_a.credit_mgr.all_credits_back(), "request credits not returned");
  endtask

  virtual task one_rsp(bit rd);
    ualink_upli_orignator_transaction t, r;
    ualink_upli_completer_transaction seen;
    bit [511:0] rnd = rand512();
    int nb = $urandom_range(1, 4);
    bit ok;
    t = ualink_upli_orignator_transaction::type_id::create("t");
    if (rd) begin
      t.rd_rsp_vld = 1;                          t.rd_rsp_vc = rnd[1:0];
      t.rd_rsp_tag = rnd[14:4];                  t.rd_rsp_status = rnd[19:16];
      t.rd_rsp_src_phys_acc_id = rnd[41:32];     t.rd_rsp_dst_phys_acc_id = rnd[73:64];
      t.rd_rsp_num_beats = nb - 1;               t.rd_rsp_data = new[nb];
      foreach (t.rd_rsp_data[b]) t.rd_rsp_data[b] = rand512();
      t.rd_rsp_data_beat_err = $urandom & ((1 << nb) - 1);
      t.rd_rsp_data_error    = (t.rd_rsp_data_beat_err != 0);
    end
    else begin
      t.wr_rsp_vld = 1;                          t.wr_rsp_vc = rnd[1:0];
      t.wr_rsp_tag = rnd[14:4];                  t.wr_rsp_status = rnd[19:16];
      t.wr_rsp_src_phys_acc_id = rnd[41:32];     t.wr_rsp_dst_phys_acc_id = rnd[73:64];
    end
    tx_ad.write_tl_upli_rsp(t);
    for (int i = 0; i < 50 && !rsp_out.try_get(r); i++) clocks(1);
    ck(r != null, "response lost");
    if (r == null) return;
    if (rd) begin
      ok = r.rd_rsp_vld && !r.wr_rsp_vld && r.rd_rsp_vc == t.rd_rsp_vc && r.rd_rsp_tag == t.rd_rsp_tag &&
           r.rd_rsp_status == t.rd_rsp_status && r.rd_rsp_src_phys_acc_id == t.rd_rsp_src_phys_acc_id &&
           r.rd_rsp_dst_phys_acc_id == t.rd_rsp_dst_phys_acc_id && r.rd_rsp_num_beats == nb - 1 &&
           r.rd_rsp_data.size() == nb && r.rd_rsp_data_beat_err == t.rd_rsp_data_beat_err;
      ck(ok, "RdRsp fields changed");
      if (ok) foreach (t.rd_rsp_data[b])
        ck(same_beat(t.rd_rsp_data[b], r.rd_rsp_data[b], t.rd_rsp_data_beat_err[b]), "RdRsp data changed");
    end
    else
      ck(r.wr_rsp_vld && !r.rd_rsp_vld && r.wr_rsp_vc == t.wr_rsp_vc && r.wr_rsp_tag == t.wr_rsp_tag &&
            r.wr_rsp_status == t.wr_rsp_status && r.wr_rsp_src_phys_acc_id == t.wr_rsp_src_phys_acc_id &&
            r.wr_rsp_dst_phys_acc_id == t.wr_rsp_dst_phys_acc_id, "WrRsp fields changed");
    seen = ualink_upli_completer_transaction::type_id::create("seen");
    seen.wr_rsp_vld = !rd;
    seen.rd_rsp_vld = rd;
    seen.rd_rsp_last = rd;
    rx_ad.write_tl_comp_mon(seen);
    clocks(5);
    ck(core_a.credit_mgr.all_credits_back(), "response credits not returned");
  endtask

  virtual task run_phase(uvm_phase phase);
    ualink_upli_completer_transaction bad;
    phase.raise_objection(this);
    wait_ready();
    repeat (12) begin
      foreach (cmds[i]) one_req(cmds[i]);
      one_rsp(0);
      one_rsp(1);
    end
    // a command the TL cannot carry is reported, not sent
    bad = ualink_upli_completer_transaction::type_id::create("bad");
    bad.req_vld = 1;
    bad.req_cmd = upli_reqcmd_e'(6'h08);
    expect_errors();
    tx_ad.write_tl_upli_req(bad);
    end_errors(1, "vendor command at the adapter");
    clocks(5);
    ck(req_out.is_empty(), "vendor command was sent");
    phase.drop_objection(this);
  endtask

endclass: ualink_tl_adapter_test

// ----------------------------------------------------------------------------
class ualink_tl_flow_control_test extends ualink_tl_pair_test_base;

  `uvm_component_utils(ualink_tl_flow_control_test)

  function new(string name = "ualink_tl_flow_control_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  // next packet at B must be p; release = its buffer becomes free at once
  function void take_b(ualink_tl_packet p, string what, bit release_it = 1);
    ualink_tl_packet g;
    if (!at_b.try_get(g)) begin ck(0, {what, ": packet missing"}); return; end
    ck(p.compare(g), {what, ": got ", g.convert2string(), ", expected ", p.convert2string()});
    if (release_it) core_b.release_packet(g);
  endfunction

  // waits until all credits are back at A; both links idle
  task drained(string what);
    for (int i = 0; i < 200 && !core_a.credit_mgr.all_credits_back(); i++) clocks(1);
    ck(core_a.credit_mgr.all_credits_back(), {what, ": credits missing: ", ualink_tl_credit_mgr::table_s(core_a.credit_mgr.avail)});
  endtask

  task restart(int unsigned cfg_cmd[5], int unsigned cfg_data[5]);
    for (int k = 0; k < 5; k++) core_b.cfg.set_credits(k, cfg_cmd[k], cfg_data[k]);
    reset_all();
    wait_ready();
    clocks(2);
  endtask

  virtual task run_phase(uvm_phase phase);
    ualink_tl_packet p[$], q, r, g, sent_req[$], sent_rsp[$], hold[$];
    int n, sent;
    phase.raise_objection(this);

    // 1. nothing is sent before the peer's initial release is complete
    q = rand_req(TL_RD);
    core_a.tx_transactor.put(q);
    while (!core_a.credit_mgr.peer_init_done) begin
      ck(core_a.tx_transactor.n_req == 0, "request sent without credits");
      clocks(1);
    end
    clocks(5);
    take_b(q, "first request");
    drained("first request");

    // 2. 3 request credits: exactly 3 of 5 Reads arrive. A response still gets through.
    restart('{0, 0, 0, 0, 3}, '{0, 0, 0, 0, 8});
    for (int i = 0; i < 5; i++) begin
      p.push_back(rand_req(TL_RD));
      core_a.tx_transactor.put(p[i]);
    end
    r = rand_rsp(1, 4);
    clocks(5);
    core_a.tx_transactor.put(r);
    clocks(30);
    ck(at_b.used() == 4 && core_a.tx_transactor.num_waiting() == 2,
          $sformatf("3 credits: %0d packets arrived, %0d waiting", at_b.used(), core_a.tx_transactor.num_waiting()));
    for (int i = 0; i < 3; i++) take_b(p[i], "Read with credit", 0);
    take_b(r, "response while requests wait", 1);
    clocks(10);
    ck(at_b.used() == 0, "Read sent without a credit");
    core_b.release_packet(p[0]);           // one buffer free: one more
    clocks(10);
    ck(at_b.used() == 1, $sformatf("one credit returned: %0d Reads arrived", at_b.used()));
    take_b(p[3], "Read after the return");
    clocks(10);
    take_b(p[4], "last Read");
    core_b.release_packet(p[1]);
    core_b.release_packet(p[2]);
    drained("request credits");
    p.delete();

    // 3. data credits: 8 beats, so 2 of 3 Writes of 4 beats. A Read may not overtake.
    restart('{0, 0, 0, 0, 7}, '{0, 0, 0, 0, 8});
    for (int i = 0; i < 3; i++) begin
      p.push_back(rand_req(TL_WR, 4));
      core_a.tx_transactor.put(p[i]);
    end
    p.push_back(rand_req(TL_RD));
    core_a.tx_transactor.put(p[3]);
    clocks(40);
    ck(at_b.used() == 2, $sformatf("8 data credits: %0d Writes of 4 beats arrived", at_b.used()));
    take_b(p[0], "Write 0");
    take_b(p[1], "Write 1");
    clocks(40);
    take_b(p[2], "Write 2");
    take_b(p[3], "Read behind the Writes");
    drained("data credits");
    p.delete();

    // 4. VC credits first, then Pool; the kind is in the field and comes back as such
    restart('{1, 2, 0, 0, 1}, '{4, 4, 0, 0, 4});
    foreach (core_a.credit_mgr.total[c, k])
      ck(core_a.credit_mgr.total[c][k] == core_b.cfg.init_credits[c][k], "initial credits differ from the peer's configuration");
    for (int i = 0; i < 6; i++) begin
      // VC 1 three times (VC, VC, Pool), VC 0 (VC), then VC 2 has to wait for the Pool
      q = rand_req(TL_WR, 1);
      q.req.vchan = (i < 3) ? 1 : (i == 3) ? 0 : 2;
      p.push_back(q);
      core_a.tx_transactor.put(q);
    end
    clocks(30);
    ck(at_b.used() == 4, $sformatf("VC and Pool credits: %0d Writes arrived, expected 4", at_b.used()));
    ck(p[0].req.pool == 0 && p[1].req.pool == 0 && p[2].req.pool == 1 && p[3].req.pool == 0, "wrong kind of credit used");
    for (int i = 0; i < 4; i++) begin void'(at_b.try_get(g)); hold.push_back(g); end
    core_b.release_packet(hold[0]);        // a VC 1 credit does not help VC 2
    clocks(10);
    ck(at_b.used() == 0, "VC 2 sent with a credit of VC 1");
    core_b.release_packet(hold[2]);        // the Pool credit does
    clocks(10);
    ck(at_b.used() == 1, "VC 2 not sent with a Pool credit");
    take_b(p[4], "VC 2 on Pool");
    clocks(10);
    take_b(p[5], "VC 2 on Pool again");
    core_b.release_packet(hold[1]);
    core_b.release_packet(hold[3]);
    drained("VC and Pool credits");
    p.delete();  hold.delete();

    // 5. more credits than one field holds (7 CMD, 31 data) need several FLITs
    restart('{0, 9, 0, 20, 40}, '{0, 40, 0, 65, 100});
    foreach (core_a.credit_mgr.total[c, k])
      ck(core_a.credit_mgr.total[c][k] == core_b.cfg.init_credits[c][k],
            $sformatf("large release: %0d of %0d credits", core_a.credit_mgr.total[c][k], core_b.cfg.init_credits[c][k]));

    // 6. held back returns: the sender stops, then goes on
    restart('{0, 0, 0, 0, 2}, '{0, 0, 0, 0, 8});
    core_b.cfg.hold_return[TL_CRD_REQ_CMD] = 1;
    for (int i = 0; i < 4; i++) begin
      p.push_back(rand_req(TL_RD));
      core_a.tx_transactor.put(p[i]);
    end
    clocks(20);
    take_b(p[0], "held 0");  take_b(p[1], "held 1");
    clocks(20);
    ck(at_b.used() == 0, "Read sent though the returns are held back");
    core_b.cfg.hold_return[TL_CRD_REQ_CMD] = 0;
    clocks(20);
    take_b(p[2], "held 2");  take_b(p[3], "held 3");
    drained("held back returns");
    p.delete();

    // 7. reset with packets waiting and in flight: nothing old may come out
    for (int i = 0; i < 6; i++) core_a.tx_transactor.put(rand_req(TL_WR, 4));
    clocks(3);
    reset_all();
    ck(core_a.tx_transactor.num_waiting() == 0 && !core_a.credit_mgr.peer_init_done, "TL not empty after reset");
    wait_ready();
    clocks(30);
    ck(at_b.used() == 0, "packet from before the reset came out");
    q = rand_req(TL_WR, 2);
    core_a.tx_transactor.put(q);
    clocks(10);
    take_b(q, "first Write after reset");
    drained("after reset");

    // 8. soak with few credits, slow returns and buffers freed at random
    core_b.cfg.credit_return_delay = 7;
    restart('{1, 0, 1, 0, 2}, '{4, 0, 4, 0, 5});
    sent = 0;
    n    = 0;
    for (int i = 0; i < 20000 && n < 250; i++) begin
      if (sent < 250 && core_a.tx_transactor.num_waiting() < 6) begin
        if ($urandom_range(1)) begin q = rand_req(); sent_req.push_back(q); end
        else                   begin q = rand_rsp(); sent_rsp.push_back(q); end
        core_a.tx_transactor.put(q);
        sent++;
      end
      while (at_b.try_get(g)) begin
        q = g.is_rsp() ? sent_rsp.pop_front() : sent_req.pop_front();   // order is kept within each
        ck(q != null && q.compare(g), {"soak: got ", g.convert2string()});
        hold.push_back(g);
        n++;
      end
      if (hold.size() > 0 && $urandom_range(2) == 0) begin
        core_b.release_packet(hold[0]);
        void'(hold.pop_front());
      end
      clocks(1);
    end
    ck(n == 250, $sformatf("soak: %0d of 250 packets arrived", n));
    foreach (hold[i]) core_b.release_packet(hold[i]);
    hold.delete();
    drained("soak");
    core_b.cfg.credit_return_delay = 0;

    // 9. the checks must see errors: a lost return, an overrun, too many credits
    restart('{0, 0, 0, 0, 2}, '{0, 0, 0, 0, 8});
    core_b.cfg.drop_returns = 1;
    q = rand_req(TL_RD);
    core_a.tx_transactor.put(q);
    clocks(10);
    take_b(q, "Read whose credit is lost");
    clocks(10);
    expect_errors();
    link_ab.check_direction(core_a, core_b, link_ba);
    end_errors(1, "lost credit return");
    reset_all();
    wait_ready();
    expect_errors();
    for (int i = 0; i < 3; i++) begin q = rand_req(TL_RD); q.req.pool = 1; core_b.credit_mgr.on_rx_packet(q); end
    end_errors(1, "receive buffer overrun");
    reset_all();
    wait_ready();
    expect_errors();
    core_a.credit_mgr.on_fc(32'h0040_0000);
    end_errors(1, "more credits than released");
    reset_all();
    wait_ready();
    clocks(5);
    phase.drop_objection(this);
  endtask

endclass: ualink_tl_flow_control_test

`endif // UALINK_TL_UNIT_TESTS_SV
