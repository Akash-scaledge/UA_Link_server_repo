`ifndef UALINK_UPLI_SCOREBOARD_SV
`define UALINK_UPLI_SCOREBOARD_SV

// ============================================================================
// [upli-sb] UPLI write/read data integrity scoreboard
//
//   One scoreboard per direction and station, e.g. sb_a2b for accelerator A's requests
//   on station 0. The ports of the station are kept apart, tags are unique per port (spec
//   2.7.4.2). The target's memory is shared by all stations; each scoreboard checks the
//   bytes that were written through its own station.
//     req_export : requester link (A0), from A's originator monitor
//     tgt_export : target link (B1), from B's completer monitor
//     tgt_cfg    : B's completer config (auto_response, cfg.mem)
//
//   Link checks (each link on its own, A0 and B1):
//     - every Request gets exactly one response, with the request's tag
//       (a response with no outstanding request of that tag is an error,
//       so a second response for the same request is caught)
//     - response type: Read/AtomicR -> RdRsp, everything else -> WrRsp; a Write
//       Message as its type in ReqMetaData says [spec-fix]
//     - a Request does not cross a 256-byte boundary (spec 2.7.4) [spec-fix]
//     - all Requests to one 256-byte region use the same port (spec 2.7.9) [ports]
//     - Requests carry the accelerator IDs of the config, req_acc_id / tgt_acc_id [acc-id]
//     - RdRsp beats: count = 64-byte blocks the Read touches, RdRspOffset 0,1,2..,
//       RdRspLast on the last beat only, RdRspNumBeats the same on all beats
//     - OrigData beats: count = ReqNumBeats+1, OrigDataOffset, OrigDataLast
//     - status OKAY, no data error, response src/dst IDs = request dst/src
//     - nothing outstanding at the end of the test (only when the target
//       completer has auto_response = 1, else reported as info)
//
//   Data integrity (end to end, A0 -> B1 -> A0):
//     - each Request seen on B1 must match the one A sent on A0 (same tag):
//       command, accelerator IDs, address, length, beats, byte enables, enabled data bytes
//     - reference memory (ref_mem, one byte per address) is updated with A's
//       write data when the Write reaches B1, in the order B receives them
//       (Write/WriteFull, bytes with ByteEn = 1, address
//       (ReqAddr & ~63) + 64*beat + byte, same as the memory model)
//     - when a Read reaches B1 the expected data is taken from ref_mem.
//       A byte never written is expected to be the target's fill byte
//       (not checked with mem.fill_random = 1); a byte that is only in
//       cfg.mem (written by a test through write_byte) is taken from there.
//     - the RdRsp is checked twice: on B1 (data out of B's completer) and on
//       A0 (data after the TL path), so a mismatch says where it went wrong
//     - at the end every byte of ref_mem must equal B's cfg.mem
//
//   Errors are `uvm_error with ID UPLI_SB:  grep UPLI_SB simv.log
//   Knobs: dup_tag_is_error (0: duplicate outstanding tag is a warning),
//          max_byte_errs (byte mismatches printed per response).
// ============================================================================

typedef class ualink_upli_scoreboard;

// ----------------------------------------------------------------------------
// [ports] which station and port each 256-byte region uses. The scoreboards of all
// stations of one direction share it.
// ----------------------------------------------------------------------------
class ualink_upli_region_map;
  protected int port_of[bit [55:0]];
  // 1 = first use, or the same port as before. Otherwise used says which one it was.
  function bit check(bit [63:0] addr, int station, int port, output string used);
    int now = 4 * station + port;
    if (!port_of.exists(addr[63:8])) port_of[addr[63:8]] = now;
    used = $sformatf("station %0d port %0d", port_of[addr[63:8]] / 4, port_of[addr[63:8]] % 4);
    return port_of[addr[63:8]] == now;
  endfunction
endclass: ualink_upli_region_map

// ----------------------------------------------------------------------------
// one Request (with its write data) or one response (with its read data)
// ----------------------------------------------------------------------------
class ualink_upli_sb_item;
  realtime   t;
  int        tag;
  int        cmd;
  bit [63:0] addr;
  int        len;         // ReqLen field
  int        num_beats;   // ReqNumBeats field
  int        meta;        // ReqMetaData field [spec-fix]
  int        bytes;       // (ReqLen+1)*4
  int        exp_beats;   // write: OrigData beats, read: RdRsp beats
  bit        has_data;    // ReqCmd[5]: OrigData follows
  bit        is_rd;       // answered with RdRsp
  int        src_id, dst_id;
  int        port, vc;
  bit        pool;
  int        status;
  int        rsp_num_beats;               // RdRspNumBeats of beat 0
  bit [`UPLI_MAX_ORIG_DATA_WIDTH-1:0]     data[$];
  bit [(`UPLI_MAX_ORIG_DATA_WIDTH/8)-1:0] be[$];
  bit [3:0]  err;                         // [tl-flit] beats with OrigDataError / RdRspDataError
  string     notes[$];                    // problems found while assembling

  function string cmd_s();
    case (cmd)
      'h03: return "Read";
      'h28: return "Write";
      'h29: return "WriteFull";
      'h2A: return "WriteMessage";
      'h30: return "AtomicR";
      'h32: return "AtomicNR";
      default: return $sformatf("Cmd0x%02h", cmd);
    endcase
  endfunction

  function string id_s();
    return $sformatf("%s Port=%0d Tag=0x%03h Addr=0x%0h", cmd_s(), port, tag, addr);
  endfunction

  // [ports] index of the request in the lists: the same tag may be in use on another port
  function int key();
    return make_key(port, tag);
  endfunction

  static function int make_key(int port, int tag);
    return (port << 16) | tag;
  endfunction
endclass: ualink_upli_sb_item

// ----------------------------------------------------------------------------
// expected read data, taken when the Read reached the target link
// ----------------------------------------------------------------------------
class ualink_upli_sb_exp;
  bit [63:0] addr;
  int        beats;
  bit [`UPLI_MAX_RD_RSP_DATA_WIDTH-1:0]     data[$];
  bit [(`UPLI_MAX_RD_RSP_DATA_WIDTH/8)-1:0] known[$];   // 0 = not checked
  int        n_fill, n_preload, n_unknown;
  bit        tgt_checked;
endclass: ualink_upli_sb_exp

// ----------------------------------------------------------------------------
// ualink_upli_sb_link : assembles and checks the traffic of ONE link
// ----------------------------------------------------------------------------
class ualink_upli_sb_link;

  string                 name;          // e.g. "A0"
  bit                    is_req_side;   // 1: requester link, 0: target link
  ualink_upli_scoreboard sb;

  protected ualink_upli_sb_item     outst[int][$];  // waiting for a response, by key()
  protected ualink_upli_sb_item     wr_q[4][$];     // writes still collecting OrigData, per port
  protected ualink_upli_transaction held_q[4][$];   // data beats seen before their Request
  protected ualink_upli_sb_item     rd_asm[int];    // RdRsp beats being collected, by key()

  int unsigned n_req, n_odata, n_wrrsp, n_rdrsp, n_rdrsp_beats;

  function new(string name, bit is_req_side, ualink_upli_scoreboard sb);
    this.name        = name;
    this.is_req_side = is_req_side;
    this.sb          = sb;
  endfunction

  // one monitor item: carries one channel (or a credit update, ignored here)
  function void write(ualink_upli_transaction t);
    if (t.req_vld)       on_req(t);
    if (t.orig_data_vld) on_odata(t);
    if (t.wr_rsp_vld)    on_wrrsp(t);
    if (t.rd_rsp_vld)    on_rdrsp(t);
  endfunction

  // ---- Request ---------------------------------------------------------------
  protected function void on_req(ualink_upli_transaction t);
    ualink_upli_sb_item r = new();
    r.t         = $realtime;
    r.tag       = int'(t.req_tag);
    r.cmd       = int'(t.req_cmd);
    r.addr      = 64'(t.req_addr);
    r.len       = int'(t.req_len);
    r.num_beats = int'(t.req_num_beats);
    r.bytes     = (r.len + 1) * 4;
    r.has_data  = t.req_cmd[5];
    r.is_rd     = t.expects_rd_rsp();   // [spec-fix] also some Write Messages
    r.meta      = int'(t.req_meta_data);
    r.src_id    = int'(t.req_src_phys_acc_id);
    r.dst_id    = int'(t.req_dst_phys_acc_id);
    r.port      = int'(t.req_port_id);
    r.vc        = int'(t.req_vc);
    r.pool      = t.req_pool;
    if (r.is_rd) begin
      // [spec-fix] last minus first 64-byte block touched; worked out here on its own,
      // not with rd_rsp_beats() of the completer. AtomicR and Write Message: 1 beat.
      r.exp_beats = 1;
      if (t.is_read_cmd()) r.exp_beats = int'(((r.addr + r.bytes - 1) >> 6) - (r.addr >> 6)) + 1;
    end else
      r.exp_beats = r.has_data ? r.num_beats + 1 : 0;
    n_req++;
    // [spec-fix] once per Request: the target link carries the same one again
    if (is_req_side && (t.req_cmd inside {UPLI_CMD_READ, UPLI_CMD_WRITE, UPLI_CMD_WRITE_FULL}) &&
        (r.addr >> 8) != ((r.addr + r.bytes - 1) >> 8))
      sb.link_err(this, $sformatf("256-BYTE BOUNDARY: %s with %0d byte(s) crosses it (spec 2.7.4)", r.id_s(), r.bytes));

    if (is_req_side) sb.check_route(this, r);

    if (!outst.exists(r.key())) outst[r.key()] = {};
    if (outst[r.key()].size() > 0) sb.dup_tag(this, r, outst[r.key()][0]);
    outst[r.key()].push_back(r);

    if (r.has_data) begin
      wr_q[r.port].push_back(r);
      while (held_q[r.port].size() > 0 && wr_q[r.port].size() > 0) on_odata(held_q[r.port].pop_front());
    end else
      sb.req_done(this, r);
  endfunction

  // ---- OrigData beat: belongs to the oldest write still collecting data on its port
  protected function void on_odata(ualink_upli_transaction t);
    ualink_upli_sb_item r;
    int b, p;
    p = int'(t.orig_data_port_id);
    if (wr_q[p].size() == 0) begin   // its Request is sampled later in this cycle
      held_q[p].push_back(t);
      return;
    end
    r = wr_q[p][0];
    n_odata++;
    r.data.push_back(t.orig_data.size() > 0 ? t.orig_data[0] : '0);
    r.be.push_back(t.orig_data_byte_en.size() > 0 ? t.orig_data_byte_en[0] : '0);
    b = r.data.size() - 1;
    if (int'(t.orig_data_offset) != b)
      sb.link_err(this, $sformatf("BEAT ORDER: %s OrigData beat %0d has OrigDataOffset %0d",
                                  r.id_s(), b, t.orig_data_offset));
    if (b < 4) r.err[b] = t.orig_data_error;   // [tl-flit]
    if (t.orig_data_error)
      sb.link_err(this, $sformatf("DATA ERROR: %s OrigDataError set on beat %0d", r.id_s(), b));
    if (t.orig_data_last && r.data.size() < r.exp_beats)
      sb.link_err(this, $sformatf("LAST EARLY: %s OrigDataLast on beat %0d, ReqNumBeats says %0d beat(s)",
                                  r.id_s(), b, r.exp_beats));
    if (!t.orig_data_last && r.data.size() >= r.exp_beats)
      sb.link_err(this, $sformatf("LAST MISSING: %s beat %0d of %0d has no OrigDataLast",
                                  r.id_s(), b, r.exp_beats));
    if (t.orig_data_last || r.data.size() >= r.exp_beats) begin
      void'(wr_q[p].pop_front());
      sb.req_done(this, r);
    end
  endfunction

  // oldest outstanding request with this port and tag (pop = remove it)
  protected function ualink_upli_sb_item find_req(int key, bit pop);
    if (!outst.exists(key) || outst[key].size() == 0) return null;
    find_req = outst[key][0];
    if (pop) begin
      void'(outst[key].pop_front());
      if (outst[key].size() == 0) outst.delete(key);
    end
  endfunction

  // ---- WrRsp -------------------------------------------------------------------
  protected function void on_wrrsp(ualink_upli_transaction t);
    ualink_upli_sb_item r;
    int tag = int'(t.wr_rsp_tag);
    n_wrrsp++;
    r = find_req(ualink_upli_sb_item::make_key(int'(t.wr_rsp_port_id), tag), 1);
    if (r == null) begin
      sb.link_err(this, $sformatf("NO MATCHING REQUEST: WrRsp Port=%0d Tag=0x%03h, no request with this tag is outstanding (wrong tag, or a second response)", t.wr_rsp_port_id, tag));
      return;
    end
    if (r.is_rd)
      sb.link_err(this, $sformatf("WRONG RESPONSE TYPE: WrRsp for %s (expected RdRsp)", r.id_s()));
    foreach (wr_q[r.port][i])
      if (wr_q[r.port][i] == r)
        sb.link_err(this, $sformatf("EARLY RESPONSE: WrRsp for %s before all its write data arrived", r.id_s()));
    if (t.wr_rsp_status != 0)
      sb.link_err(this, $sformatf("STATUS: WrRsp for %s has WrRspStatus 0x%0h", r.id_s(), t.wr_rsp_status));
    if (int'(t.wr_rsp_src_phys_acc_id) != r.dst_id || int'(t.wr_rsp_dst_phys_acc_id) != r.src_id)
      sb.link_err(this, $sformatf("IDS: WrRsp for %s has Src/Dst %0d/%0d, request had Src/Dst %0d/%0d (expected swapped)",
                                  r.id_s(), t.wr_rsp_src_phys_acc_id, t.wr_rsp_dst_phys_acc_id, r.src_id, r.dst_id));
    sb.wr_rsp_done(this, r);
  endfunction

  // ---- RdRsp beat ----------------------------------------------------------------
  protected function void on_rdrsp(ualink_upli_transaction t);
    ualink_upli_sb_item rsp, r;
    int tag = int'(t.rd_rsp_tag);
    int b, nb;
    int k = ualink_upli_sb_item::make_key(int'(t.rd_rsp_port_id), tag);
    n_rdrsp_beats++;
    if (!rd_asm.exists(k)) begin
      rsp = new();
      rsp.t             = $realtime;
      rsp.tag           = tag;
      rsp.port          = int'(t.rd_rsp_port_id);
      rsp.status        = int'(t.rd_rsp_status);
      rsp.rsp_num_beats = int'(t.rd_rsp_num_beats);
      rsp.src_id        = int'(t.rd_rsp_src_phys_acc_id);
      rsp.dst_id        = int'(t.rd_rsp_dst_phys_acc_id);
      rd_asm[k] = rsp;
    end
    rsp = rd_asm[k];
    rsp.data.push_back(t.rd_rsp_data.size() > 0 ? t.rd_rsp_data[0] : '0);
    b  = rsp.data.size() - 1;
    nb = rsp.rsp_num_beats + 1;
    if (int'(t.rd_rsp_offset) != b)
      rsp.notes.push_back($sformatf("BEAT ORDER: beat %0d has RdRspOffset %0d", b, t.rd_rsp_offset));
    if (int'(t.rd_rsp_num_beats) != rsp.rsp_num_beats)
      rsp.notes.push_back($sformatf("NUM BEATS: beat %0d has RdRspNumBeats %0d, beat 0 had %0d",
                                    b, t.rd_rsp_num_beats, rsp.rsp_num_beats));
    if (b < 4) rsp.err[b] = t.rd_rsp_data_error;   // [tl-flit]
    if (t.rd_rsp_data_error)
      rsp.notes.push_back($sformatf("DATA ERROR: RdRspDataError set on beat %0d", b));
    if (int'(t.rd_rsp_status) != rsp.status)
      rsp.notes.push_back($sformatf("STATUS: beat %0d has RdRspStatus 0x%0h, beat 0 had 0x%0h", b, t.rd_rsp_status, rsp.status));
    if (t.rd_rsp_last && rsp.data.size() < nb)
      rsp.notes.push_back($sformatf("LAST EARLY: RdRspLast on beat %0d, RdRspNumBeats says %0d beat(s)", b, nb));
    if (!t.rd_rsp_last && rsp.data.size() >= nb)
      rsp.notes.push_back($sformatf("LAST MISSING: beat %0d of %0d has no RdRspLast", b, nb));
    if (t.rd_rsp_last || rsp.data.size() >= nb) begin
      rd_asm.delete(k);
      n_rdrsp++;
      rd_rsp_complete(rsp);
    end
  endfunction

  protected function void rd_rsp_complete(ualink_upli_sb_item rsp);
    ualink_upli_sb_item r = find_req(rsp.key(), 1);
    if (r == null) begin
      sb.link_err(this, $sformatf("NO MATCHING REQUEST: RdRsp Port=%0d Tag=0x%03h (%0d beat(s)), no request with this tag is outstanding (wrong tag, or a second response)",
                                  rsp.port, rsp.tag, rsp.data.size()));
      return;
    end
    foreach (rsp.notes[i]) sb.link_err(this, $sformatf("%s (RdRsp for %s)", rsp.notes[i], r.id_s()));
    if (!r.is_rd)
      sb.link_err(this, $sformatf("WRONG RESPONSE TYPE: RdRsp for %s (expected WrRsp)", r.id_s()));
    if (rsp.data.size() != r.exp_beats)
      sb.link_err(this, $sformatf("BEAT COUNT: RdRsp for %s (%0d bytes) has %0d beat(s), expected %0d",
                                  r.id_s(), r.bytes, rsp.data.size(), r.exp_beats));
    if (rsp.status != 0)
      sb.link_err(this, $sformatf("STATUS: RdRsp for %s has RdRspStatus 0x%0h", r.id_s(), rsp.status));
    if (rsp.src_id != r.dst_id || rsp.dst_id != r.src_id)
      sb.link_err(this, $sformatf("IDS: RdRsp for %s has Src/Dst %0d/%0d, request had Src/Dst %0d/%0d (expected swapped)",
                                  r.id_s(), rsp.src_id, rsp.dst_id, r.src_id, r.dst_id));
    sb.rd_rsp_done(this, r, rsp);
  endfunction

  // ---- end of test -----------------------------------------------------------------
  // requests still waiting for a response, writes still waiting for data
  function void outstanding(ref string lines[$]);
    foreach (outst[k])
      foreach (outst[k][i])
        lines.push_back($sformatf("%s: %s sent at %.3f ns has no response", name, outst[k][i].id_s(),
                                  outst[k][i].t / 1ns));
    foreach (wr_q[p])
      foreach (wr_q[p][i])
        lines.push_back($sformatf("%s: %s has %0d of %0d write data beat(s)", name, wr_q[p][i].id_s(),
                                  wr_q[p][i].data.size(), wr_q[p][i].exp_beats));
    foreach (rd_asm[k])
      lines.push_back($sformatf("%s: RdRsp Port=%0d Tag=0x%03h stopped after %0d beat(s)", name,
                                rd_asm[k].port, rd_asm[k].tag, rd_asm[k].data.size()));
    foreach (held_q[p])
      if (held_q[p].size() > 0)
        lines.push_back($sformatf("%s: port %0d has %0d OrigData beat(s) with no Write Request", name, p, held_q[p].size()));
  endfunction

endclass: ualink_upli_sb_link

// ----------------------------------------------------------------------------
// ualink_upli_scoreboard : one direction (requester link -> target link)
// ----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_upli_sb_req)
`uvm_analysis_imp_decl(_upli_sb_tgt)

class ualink_upli_scoreboard extends uvm_scoreboard;

  `uvm_component_utils(ualink_upli_scoreboard)

  localparam int BB = `UPLI_MAX_RD_RSP_DATA_WIDTH / 8;   // bytes per beat (64)

  uvm_analysis_imp_upli_sb_req #(ualink_upli_orignator_transaction, ualink_upli_scoreboard) req_export;
  uvm_analysis_imp_upli_sb_tgt #(ualink_upli_completer_transaction, ualink_upli_scoreboard) tgt_export;

  // ---- set by the env --------------------------------------------------------
  string             dir_name      = "A->B";
  string             req_link_name = "A0";
  string             tgt_link_name = "B1";
  ualink_upli_config tgt_cfg;              // target completer config: auto_response, mem
  int                station       = 0;    // [ports]
  int                req_acc_id    = -1;   // [acc-id] accelerator IDs that the Requests must
  int                tgt_acc_id    = -1;   //          carry, -1 = not checked
  ualink_upli_region_map regions;          // [ports] shared by the stations of this direction

  // ---- knobs -----------------------------------------------------------------
  bit                dup_tag_is_error = 0; // duplicate outstanding tag: 0 = warning
  int unsigned       max_byte_errs    = 8; // byte mismatches printed per response
  int unsigned       max_end_lines    = 16;

  // ---- state -----------------------------------------------------------------
  protected ualink_upli_sb_link req_link, tgt_link;
  protected bit [7:0]           ref_mem[bit [63:0]];
  protected ualink_upli_sb_item fwd_q[int][$];   // sent on the requester link, not yet on the target link, by key()
  protected ualink_upli_sb_exp  exp_rd[int][$];  // expected read data, by key()

  // ---- statistics --------------------------------------------------------------
  int unsigned n_errors, n_warnings;
  int unsigned n_fwd, n_writes, n_bytes_written, n_reads_tgt, n_reads_e2e;
  int unsigned n_bytes_checked, n_bytes_bad, n_bytes_fill, n_bytes_preload, n_bytes_unknown;
  int unsigned n_mem_checked, n_mem_bad;

  function new(string name = "ualink_upli_scoreboard", uvm_component parent = null);
    super.new(name, parent);
    regions = new();
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    req_export = new("req_export", this);
    tgt_export = new("tgt_export", this);
    req_link   = new(req_link_name, 1, this);
    tgt_link   = new(tgt_link_name, 0, this);
  endfunction

  // ==========================================================================
  // analysis inputs
  // ==========================================================================
  virtual function void write_upli_sb_req(ualink_upli_orignator_transaction t);
    req_link.write(t);
  endfunction

  virtual function void write_upli_sb_tgt(ualink_upli_completer_transaction t);
    tgt_link.write(t);
  endfunction

  // ==========================================================================
  // reporting helpers
  // ==========================================================================
  function void link_err(ualink_upli_sb_link l, string msg);
    n_errors++;
    `uvm_error("UPLI_SB", $sformatf("[%s %s] %s", dir_name, l.name, msg))
  endfunction

  protected function void sb_err(string msg);
    n_errors++;
    `uvm_error("UPLI_SB", $sformatf("[%s] %s", dir_name, msg))
  endfunction

  // [ports] [acc-id] a Request on the requester link: right port, right accelerator IDs
  function void check_route(ualink_upli_sb_link l, ualink_upli_sb_item r);
    string used;
    if (!regions.check(r.addr, station, r.port, used))
      link_err(l, $sformatf("PORT OF REGION: %s is on station %0d port %0d, but this 256-byte region was used on %s before (spec 2.7.9)",
                            r.id_s(), station, r.port, used));
    if ((req_acc_id >= 0 && r.src_id != req_acc_id) || (tgt_acc_id >= 0 && r.dst_id != tgt_acc_id))
      link_err(l, $sformatf("ACCELERATOR ID: %s has Src/Dst 0x%03h/0x%03h, the config says 0x%03h/0x%03h",
                            r.id_s(), r.src_id, r.dst_id, req_acc_id, tgt_acc_id));
  endfunction

  function void dup_tag(ualink_upli_sb_link l, ualink_upli_sb_item r, ualink_upli_sb_item old);
    string msg = $sformatf("[%s %s] DUPLICATE TAG: %s while %s (sent at %.3f ns) is still outstanding; responses are matched oldest first",
                           dir_name, l.name, r.id_s(), old.id_s(), old.t / 1ns);
    if (dup_tag_is_error) begin
      n_errors++;
      `uvm_error("UPLI_SB", msg)
    end else begin
      n_warnings++;
      `uvm_warning("UPLI_SB", msg)
    end
  endfunction

  protected function ualink_upli_mem_model tgt_mem();
    return (tgt_cfg == null) ? null : tgt_cfg.mem;
  endfunction

  protected function bit [63:0] beat_base(bit [63:0] addr, int beat);
    return {addr[63:6], 6'b0} + 64'(BB) * beat;
  endfunction

  // ==========================================================================
  // a whole Request (with all its write data) was seen on a link
  // ==========================================================================
  function void req_done(ualink_upli_sb_link l, ualink_upli_sb_item r);
    ualink_upli_sb_item s;
    if (l.is_req_side) begin
      if (!fwd_q.exists(r.key())) fwd_q[r.key()] = {};
      fwd_q[r.key()].push_back(r);
      return;
    end
    // target link: it must be a request the requester sent
    if (fwd_q.exists(r.key()) && fwd_q[r.key()].size() > 0) begin
      s = fwd_q[r.key()].pop_front();
      if (fwd_q[r.key()].size() == 0) fwd_q.delete(r.key());
      n_fwd++;
      compare_fwd(s, r);
    end else begin
      sb_err($sformatf("NOT SENT: %s arrived on %s but %s never sent a request with this tag",
                       r.id_s(), tgt_link_name, req_link_name));
      s = r;
    end
    // the requester's version is what memory must end up holding
    if (s.cmd inside {'h28, 'h29}) apply_write(s, r.err);
    if (s.is_rd) begin
      if (!exp_rd.exists(s.key())) exp_rd[s.key()] = {};
      exp_rd[s.key()].push_back(snapshot(s));
    end
  endfunction

  // the Request on the target link must be the one sent on the requester link
  protected function void compare_fwd(ualink_upli_sb_item s, ualink_upli_sb_item r);
    string d[$];
    int    nb, bad;
    if (s.cmd       != r.cmd)       d.push_back($sformatf("Cmd 0x%02h -> 0x%02h", s.cmd, r.cmd));
    if (s.src_id != r.src_id || s.dst_id != r.dst_id)   // [acc-id] spec 2.4: unchanged end to end
      d.push_back($sformatf("Src/Dst ID 0x%03h/0x%03h -> 0x%03h/0x%03h", s.src_id, s.dst_id, r.src_id, r.dst_id));
    if (s.addr      != r.addr)      d.push_back($sformatf("Addr 0x%0h -> 0x%0h", s.addr, r.addr));
    if (s.len       != r.len)       d.push_back($sformatf("ReqLen %0d -> %0d", s.len, r.len));
    if (s.meta      != r.meta)      d.push_back($sformatf("ReqMetaData 0x%02h -> 0x%02h", s.meta, r.meta));   // [spec-fix]
    if (s.num_beats != r.num_beats) d.push_back($sformatf("ReqNumBeats %0d -> %0d", s.num_beats, r.num_beats));
    if (s.data.size() != r.data.size())
      d.push_back($sformatf("%0d -> %0d write data beat(s)", s.data.size(), r.data.size()));
    nb = (s.data.size() < r.data.size()) ? s.data.size() : r.data.size();
    for (int b = 0; b < nb; b++) begin
      if (s.be[b] != r.be[b])
        d.push_back($sformatf("beat %0d ByteEn 0x%016h -> 0x%016h", b, s.be[b], r.be[b]));
      if (b < 4 && r.err[b]) continue;   // [tl-flit] poisoned: the TL replaces its bytes (spec 5.3)
      bad = 0;
      for (int i = 0; i < BB; i++)
        if (s.be[b][i] && s.data[b][8*i +: 8] != r.data[b][8*i +: 8]) begin
          if (bad == 0)
            d.push_back($sformatf("beat %0d byte %0d (Addr 0x%0h) 0x%02h -> 0x%02h", b, i,
                                  beat_base(s.addr, b) + i, s.data[b][8*i +: 8], r.data[b][8*i +: 8]));
          bad++;
        end
      if (bad > 1) d.push_back($sformatf("beat %0d: %0d enabled data byte(s) differ in all", b, bad));
    end
    foreach (d[i])
      sb_err($sformatf("FWD MISMATCH: %s sent on %s (%.3f ns) arrived on %s (%.3f ns) changed: %s",
                       s.id_s(), req_link_name, s.t / 1ns, tgt_link_name, r.t / 1ns, d[i]));
  endfunction

  // store the enabled bytes of a write in the reference memory; the bytes of a beat
  // that arrived poisoned are not known any more [tl-flit]
  protected function void apply_write(ualink_upli_sb_item s, bit [3:0] err);
    bit [(`UPLI_MAX_ORIG_DATA_WIDTH/8)-1:0] be;
    foreach (s.data[b]) begin
      be = (b < s.be.size()) ? s.be[b] : '1;
      for (int i = 0; i < BB; i++)
        if (be[i] && b < 4 && err[b])
          ref_mem.delete(beat_base(s.addr, b) + i);
        else if (be[i]) begin
          ref_mem[beat_base(s.addr, b) + i] = s.data[b][8*i +: 8];
          n_bytes_written++;
        end
    end
    n_writes++;
  endfunction

  // expected data of a read, at the moment it reached the target
  protected function ualink_upli_sb_exp snapshot(ualink_upli_sb_item s);
    ualink_upli_mem_model m = tgt_mem();
    ualink_upli_sb_exp    e = new();
    bit [63:0] a;
    bit        w;
    bit [7:0]  v;
    bit [`UPLI_MAX_RD_RSP_DATA_WIDTH-1:0]     d;
    bit [(`UPLI_MAX_RD_RSP_DATA_WIDTH/8)-1:0] k;
    e.addr  = s.addr;
    e.beats = s.exp_beats;
    if (s.cmd == 'h2A) begin   // [spec-fix] answer to a Write Message: not memory data
      repeat (e.beats) begin e.data.push_back('0); e.known.push_back('0); end
      return e;
    end
    for (int b = 0; b < e.beats; b++) begin
      d = '0;
      k = '0;
      for (int i = 0; i < BB; i++) begin
        a = beat_base(s.addr, b) + i;
        if (ref_mem.exists(a)) begin
          d[8*i +: 8] = ref_mem[a];  k[i] = 1;
        end else if (m != null && m.is_written(a)) begin
          v = m.read_byte(a, w);     // written by the test, not over the link
          d[8*i +: 8] = v;           k[i] = 1;  e.n_preload++;
        end else if (m != null && !m.fill_random) begin
          d[8*i +: 8] = m.fill_byte; k[i] = 1;  e.n_fill++;
        end else
          e.n_unknown++;
      end
      e.data.push_back(d);
      e.known.push_back(k);
    end
    return e;
  endfunction

  // ==========================================================================
  // responses
  // ==========================================================================
  function void wr_rsp_done(ualink_upli_sb_link l, ualink_upli_sb_item r);
  endfunction

  function void rd_rsp_done(ualink_upli_sb_link l, ualink_upli_sb_item r, ualink_upli_sb_item rsp);
    ualink_upli_sb_exp e;
    string where;
    int    bad = 0, nb;
    bit [7:0] got, exp;

    if (!exp_rd.exists(r.key()) || exp_rd[r.key()].size() == 0) begin
      sb_err($sformatf("NO EXPECTED DATA: RdRsp for %s on %s, but this Read never reached %s",
                       r.id_s(), l.name, tgt_link_name));
      return;
    end
    if (l.is_req_side) begin
      e = exp_rd[r.key()].pop_front();
      if (exp_rd[r.key()].size() == 0) exp_rd.delete(r.key());
      where = $sformatf("end to end, on %s (after the TL path)", l.name);
      n_reads_e2e++;
    end else begin
      e = exp_rd[r.key()][0];
      e.tgt_checked = 1;
      where = $sformatf("at the target completer, on %s", l.name);
      n_reads_tgt++;
    end
    if (rsp.status != 0) return;   // already an error; data means nothing

    nb = (rsp.data.size() < e.beats) ? rsp.data.size() : e.beats;
    for (int b = 0; b < nb; b++)
      for (int i = 0; i < BB; i++) begin
        if (!e.known[b][i] || (b < 4 && rsp.err[b])) continue;   // [tl-flit] poisoned beat
        got = rsp.data[b][8*i +: 8];
        exp = e.data[b][8*i +: 8];
        if (l.is_req_side) n_bytes_checked++;
        if (got !== exp) begin
          if (l.is_req_side) n_bytes_bad++;
          if (bad < max_byte_errs)
            sb_err($sformatf("DATA MISMATCH %s: RdRsp for %s beat %0d byte %0d (Addr 0x%0h) = 0x%02h, expected 0x%02h%s",
                             where, r.id_s(), b, i, beat_base(e.addr, b) + i, got, exp,
                             ref_mem.exists(beat_base(e.addr, b) + i) ? "" : " (never written: fill value)"));
          bad++;
        end
      end
    if (bad > max_byte_errs)
      sb_err($sformatf("DATA MISMATCH %s: RdRsp for %s has %0d wrong byte(s) in all (first %0d shown)",
                       where, r.id_s(), bad, max_byte_errs));
    if (l.is_req_side) begin
      n_bytes_fill    += e.n_fill;
      n_bytes_preload += e.n_preload;
      n_bytes_unknown += e.n_unknown;
    end
    `uvm_info("UPLI_SB", $sformatf("[%s %s] RdRsp for %s, %0d beat(s): %s", dir_name, l.name, r.id_s(),
              rsp.data.size(), (bad == 0) ? "data matches" : $sformatf("%0d byte(s) WRONG", bad)), UVM_HIGH)
  endfunction

  // ==========================================================================
  // end of test
  // ==========================================================================
  virtual function void check_phase(uvm_phase phase);
    string lines[$];
    bit    expect_rsp = (tgt_cfg != null) && tgt_cfg.auto_response;
    ualink_upli_mem_model m = tgt_mem();
    bit [63:0] a;
    bit [7:0]  v;
    bit        w;
    super.check_phase(phase);

    req_link.outstanding(lines);
    tgt_link.outstanding(lines);
    foreach (fwd_q[tag])
      foreach (fwd_q[tag][i])
        lines.push_back($sformatf("%s: %s never arrived on %s", req_link_name, fwd_q[tag][i].id_s(), tgt_link_name));
    foreach (lines[i]) begin
      if (i >= max_end_lines) begin
        if (expect_rsp) sb_err($sformatf("INCOMPLETE: ... %0d more", lines.size() - max_end_lines));
        break;
      end
      if (expect_rsp) sb_err({"INCOMPLETE at end of test: ", lines[i]});
      else `uvm_info("UPLI_SB", $sformatf("[%s] not answered (target has auto_response = 0): %s", dir_name, lines[i]), UVM_LOW)
    end

    // reference memory against the target's memory model
    if (expect_rsp && m != null && ref_mem.first(a)) do begin
      n_mem_checked++;
      v = m.read_byte(a, w);
      if (!w || v !== ref_mem[a]) begin
        if (n_mem_bad < max_byte_errs)
          sb_err($sformatf("MEMORY: %s memory Addr 0x%0h holds 0x%02h%s, the writes seen say 0x%02h",
                           tgt_link_name, a, v, w ? "" : " (never written)", ref_mem[a]));
        n_mem_bad++;
      end
    end while (ref_mem.next(a));
    if (n_mem_bad > max_byte_errs)
      sb_err($sformatf("MEMORY: %0d byte(s) of %s memory differ from the writes seen (first %0d shown)",
                       n_mem_bad, tgt_link_name, max_byte_errs));
  endfunction

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("UPLI_SB", $sformatf({"[%s] scoreboard %s -> %s: %0d error(s), %0d warning(s)\n",
              "  requests   : %s %0d Request(s) (%0d WrRsp, %0d RdRsp), %s %0d Request(s) (%0d WrRsp, %0d RdRsp), %0d forwarded and compared\n",
              "  writes     : %0d into the reference memory, %0d byte(s); reference holds %0d byte(s)\n",
              "  reads      : %0d checked on %s, %0d checked on %s; %0d byte(s) compared end to end, %0d wrong\n",
              "               expected from: writes seen, %0d fill byte(s), %0d byte(s) preset in memory, %0d not checked (random fill)\n",
              "  memory     : %0d byte(s) of %s memory compared with the reference, %0d wrong%s"},
              dir_name, req_link_name, tgt_link_name, n_errors, n_warnings,
              req_link_name, req_link.n_req, req_link.n_wrrsp, req_link.n_rdrsp,
              tgt_link_name, tgt_link.n_req, tgt_link.n_wrrsp, tgt_link.n_rdrsp, n_fwd,
              n_writes, n_bytes_written, ref_mem.num(),
              n_reads_tgt, tgt_link_name, n_reads_e2e, req_link_name, n_bytes_checked, n_bytes_bad,
              n_bytes_fill, n_bytes_preload, n_bytes_unknown,
              n_mem_checked, tgt_link_name, n_mem_bad,
              ((tgt_cfg != null) && tgt_cfg.auto_response) ? "" : " (target auto_response = 0: not compared)"),
              UVM_LOW)
  endfunction

endclass: ualink_upli_scoreboard

`endif // UALINK_UPLI_SCOREBOARD_SV
