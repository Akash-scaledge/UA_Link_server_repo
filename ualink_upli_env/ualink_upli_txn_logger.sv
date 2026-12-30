`ifndef UALINK_UPLI_TXN_LOGGER_SV
`define UALINK_UPLI_TXN_LOGGER_SV

// ----------------------------------------------------------------------------
// [upli-trace] UPLI transaction log   [upli-trace-time] single Time column
//
//   ualink_upli_txn_logger is a passive subscriber for ONE link. Connect it to
//   the link's originator monitor (orig_monitor.orig_mon_ap): that monitor sees
//   all eight channels of the link. It writes one entry per transaction:
//     Request (+ all its OrigData beats), WrRsp, RdRsp (all beats), and one
//     line per credit update. Responses are paired with their request by tag.
//   Dir is seen from the originator of the link: TX = it sends, RX = it receives.
//   A summary is written at the end.
//   The file starts with a HOW TO READ block.
// ----------------------------------------------------------------------------

// one Request (with its write data) or one RdRsp (with its beats)
class ualink_upli_trace_rec;
  realtime start_t, end_t;
  int      tag;
  string   cmd;                                    // command name of the request
  bit [`UPLI_MAX_REQ_ADDR_WIDTH-1:0] addr;
  int      bytes;
  int      beats;                                  // beats expected
  int      port, vc;
  bit      pool;
  bit      is_rd;                                  // answered with RdRsp
  bit      has_data;
  int      status;
  bit [`UPLI_MAX_ORIG_DATA_WIDTH-1:0]     data[$];
  bit [(`UPLI_MAX_ORIG_DATA_WIDTH/8)-1:0] be[$];
  bit      has_be;
  string   notes[$];
endclass

class ualink_upli_txn_logger extends uvm_subscriber #(ualink_upli_orignator_transaction);

  `uvm_component_utils(ualink_upli_txn_logger)

  // ---- set by the env before build_phase ----------------------------------
  string link_name = "--";              // e.g. "A0"
  string orig_name = "Orig";            // who drives Req / OrigData on this link
  string comp_name = "Comp";            // who drives WrRsp / RdRsp on this link
  string file_name = "upli_trace.log";
  int    station   = 0;                 // [ports] number of the station, for the notes of mem
  // [mem-model] memory of the completer on this link (set by the env); its
  //             notes on reads of never-written bytes become "-- MEM:" lines
  ualink_upli_mem_model mem;

  // ---- files shared between loggers -----------------------------------------
  static protected int fds[string];
  static protected int users[string];
  static protected bit hdr_done[string];
  protected int fd;

  // ---- pairing ---------------------------------------------------------------
  // [ports] tags are unique per port (spec 2.7.4.2), so the index is id(port, tag)
  protected ualink_upli_trace_rec reqs[int];        // outstanding requests
  protected ualink_upli_trace_rec wr_q[4][$];       // writes still collecting data, per port
  protected ualink_upli_trace_rec rd_rsp[int];      // read responses collecting beats
  protected ualink_upli_orignator_transaction held_q[4][$];  // data beats seen before their Req

  // ---- credits: balance at the sender, key "<chan> p<port> <pool|vcN>" ------
  protected int bal[string];
  protected string infos[$];                        // [mem-model] "-- " lines for the next entry
  protected int crd_init[string];

  // ---- statistics ------------------------------------------------------------
  protected int      n_cmd[string];
  protected int      n_odata, n_wrrsp, n_rdrsp, n_rdrsp_beats, n_crd_upd, n_errors;
  protected realtime rd_lat_min, rd_lat_max, rd_lat_sum;  protected int rd_lat_n;
  protected realtime wr_lat_min, wr_lat_max, wr_lat_sum;  protected int wr_lat_n;

  // column layout (prefix of every entry; Data starts after it)
  localparam string FMT = "%-4s %15s %-3s %-11s %-4s %-17s %-15s %5s %5s %1s %-4s %-13s %11s  ";

  function new(string name = "ualink_upli_txn_logger", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  // ==========================================================================
  // phases
  // ==========================================================================
  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!fds.exists(file_name)) begin
      fds[file_name]   = $fopen(file_name, "w");
      users[file_name] = 0;
      if (fds[file_name] == 0) `uvm_error("UPLI_TRACE", $sformatf("cannot open %s", file_name))
      else                     how_to_read(fds[file_name]);
    end
    users[file_name]++;
    fd = fds[file_name];
  endfunction

  virtual function void start_of_simulation_phase(uvm_phase phase);
    super.start_of_simulation_phase(phase);
    if (fd == 0) return;
    $fdisplay(fd, "#   %-3s  %-5s (originator) -> %-5s (completer)   %s", link_name, orig_name, comp_name,
              get_full_name());
    `uvm_info("UPLI_TRACE", $sformatf("link %s (%s -> %s) logged to %s", link_name, orig_name, comp_name, file_name), UVM_LOW)
  endfunction

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    flush_incomplete();
    summary();
  endfunction

  virtual function void final_phase(uvm_phase phase);
    super.final_phase(phase);
    if (fd == 0) return;
    users[file_name]--;
    if (users[file_name] == 0) begin
      $fclose(fd);
      fds.delete(file_name);
    end
    fd = 0;
  endfunction

  // ==========================================================================
  // HOW TO READ block and column header
  // ==========================================================================
  protected function void how_to_read(int f);
    $fdisplay(f, "##################################################################################################");
    $fdisplay(f, "# UALink UPLI transaction log : %s", file_name);
    $fdisplay(f, "##################################################################################################");
    $fdisplay(f, "# HOW TO READ THIS LOG");
    $fdisplay(f, "#   This file has ONE UPLI link: %s = originator, %s = completer.", orig_name, comp_name);
    $fdisplay(f, "#   File name: upli_acc<ID>_s<station>_orig<APP|TL>_comp<TL|APP>.log. <ID> is the accelerator");
    $fdisplay(f, "#   that the link is in, orig and comp say who is originator and completer:");
    $fdisplay(f, "#     origAPP_compTL : requests that this accelerator makes, and the responses it gets");
    $fdisplay(f, "#     origTL_compAPP : requests that came from the other accelerator, and the answers to them");
    $fdisplay(f, "#   A request is in two files, with the same Tag: origAPP_compTL of the accelerator that");
    $fdisplay(f, "#   makes it, then origTL_compAPP of the accelerator that answers it.");
    $fdisplay(f, "#   One entry = one transaction. It is printed once its last data beat has arrived, so an");
    $fdisplay(f, "#   entry with several beats can come after a line with a later Time. A blank line follows");
    $fdisplay(f, "#   every entry that has data or a problem.");
    $fdisplay(f, "#");
    $fdisplay(f, "#   Link      short name of the link, the same in all lines of this file");
    $fdisplay(f, "#   Time      time in ns of the transaction: the Request (all its fields are sent in one");
    $fdisplay(f, "#             cycle, UPLI is parallel) or the first beat of a response. Write data beats");
    $fdisplay(f, "#             start in the Request's cycle and follow in the next turns of its port:");
    $fdisplay(f, "#             one per cycle with 1 port, one every 4 cycles with 4 ports.");
    $fdisplay(f, "#   Dir       seen from the originator, %s:", orig_name);
    $fdisplay(f, "#             TX = it sends    : Request with write data, WrRsp and RdRsp credits");
    $fdisplay(f, "#             RX = it receives : WrRsp, RdRsp, Request and write data credits");
    $fdisplay(f, "#   Type      Request    : Request + all its OrigData (write data) beats");
    $fdisplay(f, "#             WrRsp      : write response");
    $fdisplay(f, "#             RdRsp      : read response, all data beats");
    $fdisplay(f, "#             CreditInit : initial credits (sent before *CreditInitDone)");
    $fdisplay(f, "#             CreditRet  : credits given back after the receiver took a beat");
    $fdisplay(f, "#   Tag       request tag, hex (responses carry the tag of their request)");
    $fdisplay(f, "#   Cmd/Status  Request: command.  WrRsp/RdRsp: status, and the request's command in ().");
    $fdisplay(f, "#               Credit lines: channel and how many credits were given, e.g. Req +1");
    $fdisplay(f, "#   Address   request address, hex (responses repeat their request's address)");
    $fdisplay(f, "#   Bytes     request size in bytes = (ReqLen+1)*4");
    $fdisplay(f, "#   Beats     data beats (64 B each)");
    $fdisplay(f, "#   P         UPLI port of the station: 0 for x4, 0..1 for x2, 0..3 for x1");
    $fdisplay(f, "#   VC        credit type used: pool = shared pool credit, vc<n> = virtual channel n");
    $fdisplay(f, "#   CrdLeft   credits the SENDER has left after this transaction, per channel:");
    $fdisplay(f, "#             Req = request, Dat = write data (OrigData), WrRsp, RdRsp. On credit lines it");
    $fdisplay(f, "#             is the balance after the credits were added. A 0 that stays 0 = stalled.");
    $fdisplay(f, "#   Lat(ns)   responses: time from the Request to the response's last beat, on this link");
    $fdisplay(f, "#   Data      hex, 4 dwords per row, DW0 (lowest address) first. (D0) = beat 0. A 64-byte");
    $fdisplay(f, "#             beat takes 4 rows. Write data rows end with be=<byte enables of that row>.");
    $fdisplay(f, "#   ** ...    a problem with the entry above it. Find them all: grep -F '**' upli_*.log");
    $fdisplay(f, "#             NO CREDIT, DUPLICATE TAG, NO MATCHING REQUEST, WRONG RESPONSE TYPE, BEAT COUNT,");
    $fdisplay(f, "#             BEAT ORDER, LAST EARLY, LAST MISSING, DATA ERROR, STATUS, INCOMPLETE");
    $fdisplay(f, "#   -- ...    information about the entry above, not a problem. Find them: grep -F -- '-- ' upli_*.log");
    $fdisplay(f, "#             MEM: bytes read that were never written (the completer returned its fill value)");
    $fdisplay(f, "#   Summary   at the end of the file: counts, latency, credits, outstanding tags.");
    $fdisplay(f, "#   Handy     grep -v Credit (no credit lines)   grep ' TX ' (one direction)   grep ' 01a ' (one tag)");
    $fdisplay(f, "#");
    $fdisplay(f, "# LINK IN THIS FILE");
  endfunction

  protected function void header();
    string h;
    if (hdr_done.exists(file_name)) return;
    hdr_done[file_name] = 1;
    h = $sformatf(FMT, "Link", "Time(ns)", "Dir", "Type", "Tag", "Cmd/Status", "Address",
                  "Bytes", "Beats", "P", "VC", "CrdLeft", "Lat(ns)");
    $fdisplay(fd, "");
    $fdisplay(fd, "%sData (hex)", h);
    $fdisplay(fd, "%s", dashes(h.len() + 50));
  endfunction

  // ==========================================================================
  // helpers
  // ==========================================================================
  protected function int id(int port, int tag);
    return (port << 16) | tag;
  endfunction

  protected function string dashes(int n);
    string s = "";
    repeat (n) s = {s, "-"};
    return s;
  endfunction

  protected function string spaces(int n);
    string s = "";
    repeat (n) s = {s, " "};
    return s;
  endfunction

  protected function string ns(realtime t);
    return $sformatf("%.3f", t / 1ns);
  endfunction

  protected function string vcp(bit pool, int vc);
    return pool ? "pool" : $sformatf("vc%0d", vc);
  endfunction

  protected function string cmd_s(upli_reqcmd_e c);
    string n = c.name();
    if (n == "") return $sformatf("CMD_0x%02h", c);
    if (n.len() > 9 && n.substr(0, 8) == "UPLI_CMD_") n = n.substr(9, n.len()-1);
    return n;
  endfunction

  protected function string status_s(int s);
    return (s == 0) ? "OKAY" : $sformatf("ERR_0x%0h", s);
  endfunction

  protected function string key(string chan, int port, bit pool, int vc);
    return $sformatf("%s p%0d %s", chan, port, vcp(pool, vc));
  endfunction

  protected function int get_bal(string k);
    return bal.exists(k) ? bal[k] : 0;
  endfunction

  // use one credit of the sender; returns 0 if it had none
  protected function bit consume(string k);
    if (!bal.exists(k)) bal[k] = 0;
    bal[k]--;
    return bal[k] >= 0;
  endfunction

  protected function void latency(bit is_rd, realtime l);
    if (is_rd) begin
      if (rd_lat_n == 0 || l < rd_lat_min) rd_lat_min = l;
      if (rd_lat_n == 0 || l > rd_lat_max) rd_lat_max = l;
      rd_lat_sum += l; rd_lat_n++;
    end else begin
      if (wr_lat_n == 0 || l < wr_lat_min) wr_lat_min = l;
      if (wr_lat_n == 0 || l > wr_lat_max) wr_lat_max = l;
      wr_lat_sum += l; wr_lat_n++;
    end
  endfunction

  protected function string tag_s(int t);
    return $sformatf("%03h", t);
  endfunction

  // one data row: 4 dwords of beat b, row r (bytes 16r .. 16r+15)
  protected function string data_row(ualink_upli_trace_rec r, int b, int row);
    string s = (row == 0) ? $sformatf("(D%0d) ", b) : "     ";
    for (int i = 0; i < 4; i++)
      s = {s, $sformatf("%08h ", r.data[b][32*(4*row+i) +: 32])};
    if (r.has_be && b < r.be.size())
      s = {s, $sformatf(" be=%04h", r.be[b][16*row +: 16])};
    return s;
  endfunction

  // print one entry: main line, data rows, problem notes
  protected function void entry(string typ, string dir, realtime t0, realtime t1, string tag,
                                string cmd, string addr, string bytes, string beats, string port,
                                string vc, string crd, string lat, ualink_upli_trace_rec dr,
                                string notes[$]);
    string pre;
    int    rows, per;
    if (fd == 0) return;
    header();
    pre  = $sformatf(FMT, link_name, ns(t0), dir, typ, tag, cmd, addr, bytes, beats, port,
                     vc, crd, lat);
    per  = `UPLI_MAX_ORIG_DATA_WIDTH / 128;      // rows of 4 dwords per beat
    rows = (dr == null) ? 0 : dr.data.size() * per;
    if (rows == 0) $fdisplay(fd, "%s", pre);
    for (int i = 0; i < rows; i++)
      $fdisplay(fd, "%s%s", (i == 0) ? pre : spaces(pre.len()), data_row(dr, i / per, i % per));
    foreach (notes[i]) begin
      $fdisplay(fd, "%s** %s", spaces(5), notes[i]);
      n_errors++;
    end
    foreach (infos[i]) $fdisplay(fd, "%s-- %s", spaces(5), infos[i]);
    if (rows > 0 || notes.size() > 0 || infos.size() > 0) $fdisplay(fd, "");
    infos.delete();
  endfunction

  // ==========================================================================
  // analysis write: each item carries one channel
  // ==========================================================================
  virtual function void write(ualink_upli_orignator_transaction t);
    int num[4];
    int vc[4];

    if (t.req_vld)       on_req(t);
    if (t.orig_data_vld) on_odata(t);
    if (t.wr_rsp_vld)    on_wrrsp(t);
    if (t.rd_rsp_vld)    on_rdrsp(t);

    if (t.req_credit_vld != 0) begin
      num[0] = t.req_credit_port0_num; num[1] = t.req_credit_port1_num;
      num[2] = t.req_credit_port2_num; num[3] = t.req_credit_port3_num;
      vc[0]  = t.req_credit_port0_vc;  vc[1]  = t.req_credit_port1_vc;
      vc[2]  = t.req_credit_port2_vc;  vc[3]  = t.req_credit_port3_vc;
      on_credit("Req", 0, t.req_credit_vld, t.req_credit_pool, t.req_credit_init_done, num, vc);
    end
    if (t.orig_data_credit_vld != 0) begin
      num[0] = t.orig_data_credit_port0_num; num[1] = t.orig_data_credit_port1_num;
      num[2] = t.orig_data_credit_port2_num; num[3] = t.orig_data_credit_port3_num;
      vc[0]  = t.orig_data_credit_port0_vc;  vc[1]  = t.orig_data_credit_port1_vc;
      vc[2]  = t.orig_data_credit_port2_vc;  vc[3]  = t.orig_data_credit_port3_vc;
      on_credit("Dat", 0, t.orig_data_credit_vld, t.orig_data_credit_pool, t.orig_data_credit_init_done, num, vc);
    end
    if (t.wr_rsp_credit_vld != 0) begin
      num[0] = t.wr_rsp_credit_port0_num; num[1] = t.wr_rsp_credit_port1_num;
      num[2] = t.wr_rsp_credit_port2_num; num[3] = t.wr_rsp_credit_port3_num;
      vc[0]  = t.wr_rsp_credit_port0_vc;  vc[1]  = t.wr_rsp_credit_port1_vc;
      vc[2]  = t.wr_rsp_credit_port2_vc;  vc[3]  = t.wr_rsp_credit_port3_vc;
      on_credit("WrRsp", 1, t.wr_rsp_credit_vld, t.wr_rsp_credit_pool, t.wr_rsp_credit_init_done, num, vc);
    end
    if (t.rd_rsp_credit_vld != 0) begin
      num[0] = t.rd_rsp_credit_port0_num; num[1] = t.rd_rsp_credit_port1_num;
      num[2] = t.rd_rsp_credit_port2_num; num[3] = t.rd_rsp_credit_port3_num;
      vc[0]  = t.rd_rsp_credit_port0_vc;  vc[1]  = t.rd_rsp_credit_port1_vc;
      vc[2]  = t.rd_rsp_credit_port2_vc;  vc[3]  = t.rd_rsp_credit_port3_vc;
      on_credit("RdRsp", 1, t.rd_rsp_credit_vld, t.rd_rsp_credit_pool, t.rd_rsp_credit_init_done, num, vc);
    end
  endfunction

  // ==========================================================================
  // Request
  // ==========================================================================
  protected function void on_req(ualink_upli_orignator_transaction t);
    ualink_upli_trace_rec r = new();
    r.start_t  = $realtime;
    r.end_t    = $realtime;
    r.tag      = t.req_tag;
    r.cmd      = cmd_s(t.req_cmd);
    r.addr     = t.req_addr;
    r.bytes    = (t.req_len + 1) * 4;
    r.has_data = t.req_cmd[5];
    r.beats    = r.has_data ? t.req_num_beats + 1 : 0;
    r.port     = t.req_port_id;
    r.pool     = t.req_pool;
    r.vc       = t.req_vc;
    r.has_be   = 1;
    r.is_rd    = t.expects_rd_rsp();   // answered with RdRsp [spec-fix]
    if (t.is_write_message_cmd()) r.bytes = r.beats * 64;   // [spec-fix] its ReqLen is no length

    if (!consume(key("Req", r.port, r.pool, r.vc)))
      r.notes.push_back("NO CREDIT: Request sent with no Request credit left");
    if (reqs.exists(id(r.port, r.tag)))
      r.notes.push_back($sformatf("DUPLICATE TAG: tag %03h still outstanding (%s sent at %s ns)",
                                  r.tag, reqs[id(r.port, r.tag)].cmd, ns(reqs[id(r.port, r.tag)].start_t)));
    reqs[id(r.port, r.tag)] = r;
    n_cmd[r.cmd]++;

    if (r.has_data) begin
      wr_q[r.port].push_back(r);
      while (held_q[r.port].size() > 0) on_odata(held_q[r.port].pop_front());   // beats sampled before the Req this cycle
    end else
      print_req(r);
  endfunction

  protected function void print_req(ualink_upli_trace_rec r);
    string c = $sformatf("Req:%0d", get_bal(key("Req", r.port, r.pool, r.vc)));
    if (r.has_data) c = {c, $sformatf(" Dat:%0d", get_bal(key("Dat", r.port, r.pool, r.vc)))};
    entry("Request", "TX", r.start_t, r.end_t, tag_s(r.tag), r.cmd,
          $sformatf("%015h", r.addr), $sformatf("%0d", r.bytes),
          r.has_data ? $sformatf("%0d", r.data.size()) : "-", $sformatf("%0d", r.port),
          vcp(r.pool, r.vc), c, "", r, r.notes);
  endfunction

  // ==========================================================================
  // OrigData beat: belongs to the oldest write still collecting data
  // ==========================================================================
  protected function void on_odata(ualink_upli_orignator_transaction t);
    ualink_upli_trace_rec r;
    int b, p;
    p = t.orig_data_port_id;
    if (wr_q[p].size() == 0) begin
      held_q[p].push_back(t);
      return;
    end
    r = wr_q[p][0];
    n_odata++;
    r.end_t = $realtime;
    r.data.push_back(t.orig_data.size() > 0 ? t.orig_data[0] : '0);
    r.be.push_back(t.orig_data_byte_en.size() > 0 ? t.orig_data_byte_en[0] : '0);
    b = r.data.size() - 1;
    if (!consume(key("Dat", t.orig_data_port_id, t.orig_data_pool, t.orig_data_vc)))
      r.notes.push_back($sformatf("NO CREDIT: data beat %0d sent with no OrigData credit left", b));
    if (t.orig_data_offset != b)
      r.notes.push_back($sformatf("BEAT ORDER: beat %0d has OrigDataOffset %0d", b, t.orig_data_offset));
    if (t.orig_data_error)
      r.notes.push_back($sformatf("DATA ERROR: OrigDataError set on beat %0d", b));
    if (t.orig_data_last && r.data.size() < r.beats)
      r.notes.push_back($sformatf("LAST EARLY: Last on beat %0d, ReqNumBeats says %0d beats", b, r.beats));
    if (!t.orig_data_last && r.data.size() >= r.beats)
      r.notes.push_back($sformatf("LAST MISSING: beat %0d of %0d has no OrigDataLast", b, r.beats));
    if (t.orig_data_last || r.data.size() >= r.beats) begin
      void'(wr_q[p].pop_front());
      print_req(r);
    end
  endfunction

  // ==========================================================================
  // WrRsp
  // ==========================================================================
  protected function void on_wrrsp(ualink_upli_orignator_transaction t);
    ualink_upli_trace_rec r;
    string notes[$];
    string c = "", a = "", b = "", lat = "";
    int    tag = t.wr_rsp_tag;
    n_wrrsp++;
    if (!consume(key("WrRsp", t.wr_rsp_port_id, t.wr_rsp_pool, t.wr_rsp_vc)))
      notes.push_back("NO CREDIT: WrRsp sent with no WrRsp credit left");
    if (t.wr_rsp_status != 0) notes.push_back($sformatf("STATUS: WrRspStatus = 0x%0h", t.wr_rsp_status));
    if (reqs.exists(id(t.wr_rsp_port_id, tag))) begin
      r   = reqs[id(t.wr_rsp_port_id, tag)];
      c   = $sformatf(" (%s)", r.cmd);
      a   = $sformatf("%015h", r.addr);
      b   = $sformatf("%0d", r.bytes);
      lat = ns($realtime - r.start_t);
      if (r.is_rd) notes.push_back($sformatf("WRONG RESPONSE TYPE: WrRsp for a %s", r.cmd));
      latency(0, $realtime - r.start_t);
      reqs.delete(id(t.wr_rsp_port_id, tag));
    end else
      notes.push_back($sformatf("NO MATCHING REQUEST: no outstanding request with tag %03h", tag));
    entry("WrRsp", "RX", $realtime, $realtime, tag_s(tag),
          {status_s(t.wr_rsp_status), c}, a, b, "-", $sformatf("%0d", t.wr_rsp_port_id),
          vcp(t.wr_rsp_pool, t.wr_rsp_vc),
          $sformatf("WrRsp:%0d", get_bal(key("WrRsp", t.wr_rsp_port_id, t.wr_rsp_pool, t.wr_rsp_vc))),
          lat, null, notes);
  endfunction

  // ==========================================================================
  // RdRsp beat: collect per tag, print on the last beat
  // ==========================================================================
  protected function void on_rdrsp(ualink_upli_orignator_transaction t);
    ualink_upli_trace_rec r;
    int tag = t.rd_rsp_tag;
    int b, k;
    k = id(t.rd_rsp_port_id, tag);
    n_rdrsp_beats++;
    if (!rd_rsp.exists(k)) begin
      r = new();
      r.start_t = $realtime;
      r.tag     = tag;
      r.beats   = t.rd_rsp_num_beats + 1;
      r.port    = t.rd_rsp_port_id;
      r.pool    = t.rd_rsp_pool;
      r.vc      = t.rd_rsp_vc;
      r.status  = t.rd_rsp_status;
      rd_rsp[k] = r;
    end
    r = rd_rsp[k];
    r.end_t = $realtime;
    r.data.push_back(t.rd_rsp_data.size() > 0 ? t.rd_rsp_data[0] : '0);
    b = r.data.size() - 1;
    if (!consume(key("RdRsp", t.rd_rsp_port_id, t.rd_rsp_pool, t.rd_rsp_vc)))
      r.notes.push_back($sformatf("NO CREDIT: RdRsp beat %0d sent with no RdRsp credit left", b));
    if (t.rd_rsp_offset != b)
      r.notes.push_back($sformatf("BEAT ORDER: beat %0d has RdRspOffset %0d", b, t.rd_rsp_offset));
    if (t.rd_rsp_data_error)
      r.notes.push_back($sformatf("DATA ERROR: RdRspDataError set on beat %0d", b));
    if (t.rd_rsp_status != 0)
      r.status = t.rd_rsp_status;
    if (t.rd_rsp_last || r.data.size() >= r.beats) begin
      if (!t.rd_rsp_last)
        r.notes.push_back($sformatf("LAST MISSING: beat %0d of %0d has no RdRspLast", b, r.beats));
      else if (r.data.size() != r.beats)
        r.notes.push_back($sformatf("BEAT COUNT: %0d beats, RdRspNumBeats says %0d", r.data.size(), r.beats));
      rd_rsp.delete(k);
      print_rdrsp(r);
    end
  endfunction

  protected function void print_rdrsp(ualink_upli_trace_rec r);
    ualink_upli_trace_rec q;
    string c = "", a = "", b = "", lat = "";
    n_rdrsp++;
    if (r.status != 0) r.notes.push_back($sformatf("STATUS: RdRspStatus = 0x%0h", r.status));
    if (reqs.exists(id(r.port, r.tag))) begin
      q   = reqs[id(r.port, r.tag)];
      c   = $sformatf(" (%s)", q.cmd);
      a   = $sformatf("%015h", q.addr);
      b   = $sformatf("%0d", q.bytes);
      lat = ns(r.end_t - q.start_t);
      if (!q.is_rd) r.notes.push_back($sformatf("WRONG RESPONSE TYPE: RdRsp for a %s", q.cmd));
      latency(1, r.end_t - q.start_t);
      reqs.delete(id(r.port, r.tag));
    end else
      r.notes.push_back($sformatf("NO MATCHING REQUEST: no outstanding request with tag %03h", r.tag));
    if (mem != null) begin
      string m = mem.take_rd_note(ualink_upli_mem_model::note_key(station, r.port, r.tag));
      if (m != "") infos.push_back(m);
    end
    entry("RdRsp", "RX", r.start_t, r.end_t, tag_s(r.tag),
          {status_s(r.status), c}, a, b, $sformatf("%0d", r.data.size()), $sformatf("%0d", r.port),
          vcp(r.pool, r.vc), $sformatf("RdRsp:%0d", get_bal(key("RdRsp", r.port, r.pool, r.vc))),
          lat, r, r.notes);
  endfunction

  // ==========================================================================
  // credit update: one line per port that carries credits this cycle
  //   to_comp = 0 : completer gives Req / Dat credits to the originator
  //   to_comp = 1 : originator gives WrRsp / RdRsp credits to the completer
  // ==========================================================================
  protected function void on_credit(string chan, bit to_comp, bit [3:0] vld, bit [3:0] pool,
                                    bit [3:0] init_done, int num[4], int vc[4]);
    string none[$];
    string k;
    for (int p = 0; p < 4; p++) begin
      if (vld[p]) begin
        k = key(chan, p, pool[p], vc[p]);
        if (!bal.exists(k)) bal[k] = 0;
        bal[k] += num[p] + 1;
        if (!init_done[p]) crd_init[k] = (crd_init.exists(k) ? crd_init[k] : 0) + num[p] + 1;
        n_crd_upd++;
        entry(init_done[p] ? "CreditRet" : "CreditInit",
              to_comp ? "TX" : "RX",
              $realtime, $realtime, "", $sformatf("%s +%0d", chan, num[p] + 1), "", "", "",
              $sformatf("%0d", p), vcp(pool[p], vc[p]), $sformatf("%s:%0d", chan, bal[k]), "",
              null, none);
      end
    end
  endfunction

  // ==========================================================================
  // end of test
  // ==========================================================================
  protected function void flush_incomplete();
    int t;
    foreach (wr_q[p]) begin
      foreach (wr_q[p][i]) begin
        wr_q[p][i].notes.push_back($sformatf("INCOMPLETE: test ended after %0d of %0d data beats",
                                             wr_q[p][i].data.size(), wr_q[p][i].beats));
        print_req(wr_q[p][i]);
      end
      wr_q[p].delete();
    end
    if (rd_rsp.first(t)) do begin
      rd_rsp[t].notes.push_back($sformatf("INCOMPLETE: test ended after %0d of %0d read beats",
                                          rd_rsp[t].data.size(), rd_rsp[t].beats));
      print_rdrsp(rd_rsp[t]);
    end while (rd_rsp.next(t));
    rd_rsp.delete();
  endfunction

  protected function void summary();
    string s, k;
    int    t;
    if (fd == 0) return;
    $fdisplay(fd, "");
    $fdisplay(fd, "+==============================================================================");
    $fdisplay(fd, "| Summary  link %s : %s -> %s", link_name, orig_name, comp_name);
    $fdisplay(fd, "+------------------------------------------------------------------------------");
    s = "";
    if (n_cmd.first(k)) do s = {s, $sformatf("%s=%0d  ", k, n_cmd[k])}; while (n_cmd.next(k));
    $fdisplay(fd, "| Requests          : %s", (s == "") ? "none" : s);
    $fdisplay(fd, "| Write data beats  : %0d", n_odata);
    $fdisplay(fd, "| WrRsp             : %0d", n_wrrsp);
    $fdisplay(fd, "| RdRsp             : %0d  (%0d beats)", n_rdrsp, n_rdrsp_beats);
    if (rd_lat_n > 0)
      $fdisplay(fd, "| Read  latency (ns): min %s  avg %s  max %s  over %0d", ns(rd_lat_min),
                ns(rd_lat_sum / rd_lat_n), ns(rd_lat_max), rd_lat_n);
    if (wr_lat_n > 0)
      $fdisplay(fd, "| Write latency (ns): min %s  avg %s  max %s  over %0d", ns(wr_lat_min),
                ns(wr_lat_sum / wr_lat_n), ns(wr_lat_max), wr_lat_n);
    $fdisplay(fd, "| Credit updates    : %0d", n_crd_upd);
    $fdisplay(fd, "| Credits           :  %-20s %7s   %11s", "channel port vc", "initial", "left at end");
    if (bal.first(k)) do
      $fdisplay(fd, "|                       %-20s %7s   %11d", k,
                crd_init.exists(k) ? $sformatf("%0d", crd_init[k]) : "-", bal[k]);
    while (bal.next(k));
    if (reqs.num() == 0)
      $fdisplay(fd, "| Outstanding       : none (every request got its response)");
    else begin
      $fdisplay(fd, "| Outstanding       : %0d request(s) never got a response:", reqs.num());
      if (reqs.first(t)) do
        $fdisplay(fd, "|                       port %0d tag %03h  %-17s addr %015h  sent at %s ns",
                  reqs[t].port, reqs[t].tag, reqs[t].cmd, reqs[t].addr, ns(reqs[t].start_t));
      while (reqs.next(t));
    end
    if (mem != null)
      $fdisplay(fd, "| Memory (%s)%s: %0d byte(s) stored, %0d write(s), %0d read(s), %0d never-written byte(s) read",
                comp_name, spaces((comp_name.len() < 9) ? 9 - comp_name.len() : 0), mem.num_bytes(),
                mem.n_writes, mem.n_reads, mem.n_bytes_unwritten_read);
    $fdisplay(fd, "| Problems (**)     : %0d", n_errors);
    $fdisplay(fd, "+==============================================================================");

    if (reqs.num() > 0 || n_errors > 0)
      `uvm_info("UPLI_TRACE", $sformatf("link %s: %0d outstanding request(s), %0d problem(s) - see %s",
                link_name, reqs.num(), n_errors, file_name), UVM_LOW)
  endfunction

endclass : ualink_upli_txn_logger

`endif // UALINK_UPLI_TXN_LOGGER_SV
