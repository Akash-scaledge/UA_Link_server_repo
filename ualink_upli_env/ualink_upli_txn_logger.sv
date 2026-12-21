`ifndef UALINK_UPLI_TXN_LOGGER_SV
`define UALINK_UPLI_TXN_LOGGER_SV

// ----------------------------------------------------------------------------
// ualink_upli_txn_logger : [upli-trace] UPLI transaction log for one link
//
//   Passive. Connect it to an originator agent's orig_monitor.orig_mon_ap;
//   that monitor sees all eight channels of the link (Req, OrigData, WrRsp,
//   RdRsp and the four credit channels). One line per beat / credit update,
//   fixed-width columns, written to file_name (several loggers can share one
//   file). Responses are paired with their request by tag and show latency.
//   A summary per link is written at the end of the test.
//
//   Enable in the env with +UPLI_TRACE; +UPLI_TRACE_VERBOSE adds the data and
//   byte enables of every beat.
//
//   Columns:
//     TIME    simulation time of the clock edge the beat was sampled on
//     LINK    link name (legend at the top of the file)
//     CHAN    REQ / ODATA / WRRSP / RDRSP, or CRD:<channel> for a credit update
//     P       port
//     VC      pool or vc<n>
//     TAG     ReqTag / WrRspTag / RdRspTag (OrigData: tag of its Write)
//     CMD     command (requests), status (responses)
//     ADDR    request address
//     SIZE    request bytes ((ReqLen+1)*4)
//     BEAT    beat / beats
//     INFO    credit balance after the beat (crd=), latency (lat=), flags
// ----------------------------------------------------------------------------
class ualink_upli_txn_logger extends uvm_subscriber #(ualink_upli_orignator_transaction);

  `uvm_component_utils(ualink_upli_txn_logger)

  // ---- set by the env before build_phase ----------------------------------
  string link_name = "--";              // short name, e.g. "A0"
  string link_desc = "";                // e.g. "A app orig -> TL-A comp"
  string file_name = "upli_trace.log";

  bit    verbose;

  // ---- files shared between loggers -----------------------------------------
  static protected int fds[string];
  static protected int users[string];
  protected int fd;

  // ---- request / response pairing (by tag) -----------------------------------
  protected realtime req_time [int];
  protected string   req_cmd_s[int];
  protected bit      req_is_rd[int];
  protected int      rd_beats_seen[int];

  // ---- OrigData ownership: writes whose data beats are still expected --------
  protected int      wr_tag_q[$];
  protected int      wr_left_q[$];
  protected int      wr_total_q[$];
  protected ualink_upli_orignator_transaction held_q[$];   // beats seen before their Req (same cycle)

  // ---- credits: balance at the sender, key "<chan> p<port> <pool|vcN>" ------
  protected int      bal[string];

  // ---- statistics ------------------------------------------------------------
  protected int      n_cmd[string];
  protected int      n_odata, n_wrrsp, n_rdrsp, n_rdrsp_beats, n_crd_upd, n_unmatched, n_neg_crd;
  protected realtime rd_lat_min, rd_lat_max, rd_lat_sum;  protected int rd_lat_n;
  protected realtime wr_lat_min, wr_lat_max, wr_lat_sum;  protected int wr_lat_n;

  function new(string name = "ualink_upli_txn_logger", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  // --------------------------------------------------------------------------
  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    verbose = $test$plusargs("UPLI_TRACE_VERBOSE");
    if (!fds.exists(file_name)) begin
      fds[file_name]   = $fopen(file_name, "w");
      users[file_name] = 0;
      if (fds[file_name] == 0)
        `uvm_error("UPLI_TRACE", $sformatf("cannot open %s", file_name))
      else begin
        how_to_read(fds[file_name]);
      end
    end
    users[file_name]++;
    fd = fds[file_name];
  endfunction

  virtual function void start_of_simulation_phase(uvm_phase phase);
    super.start_of_simulation_phase(phase);
    if (fd == 0) return;
    $fdisplay(fd, "#   link %-3s : %s  (%s)", link_name, link_desc, get_full_name());
    `uvm_info("UPLI_TRACE", $sformatf("link %s (%s) -> %s", link_name, link_desc, file_name), UVM_LOW)
  endfunction

  // HOW TO READ block at the top of every log file
  protected function void how_to_read(int f);
    $fdisplay(f, "# ==============================================================================");
    $fdisplay(f, "# UALink UPLI transaction log : %s", file_name);
    $fdisplay(f, "# ==============================================================================");
    $fdisplay(f, "# HOW TO READ THIS LOG");
    $fdisplay(f, "#   upli_A2B.log = requests made by accelerator A (links A0, B1) and B's responses.");
    $fdisplay(f, "#   upli_B2A.log = requests made by accelerator B (links B0, A1) and A's responses.");
    $fdisplay(f, "#   A request is logged once per hop: e.g. A's Read appears on A0 (A app -> TL-A)");
    $fdisplay(f, "#   and again on B1 (TL-B -> B app) with the same TAG; its RdRsp comes back on B1");
    $fdisplay(f, "#   first, then on A0. One line = one beat or one credit update, in time order.");
    $fdisplay(f, "#");
    $fdisplay(f, "#   TIME   time of the clock edge the beat was sampled on");
    $fdisplay(f, "#   LINK   link the beat was seen on (see the link list below)");
    $fdisplay(f, "#   CHAN   REQ    request          (originator -> completer)");
    $fdisplay(f, "#          ODATA  write data beat  (originator -> completer)");
    $fdisplay(f, "#          WRRSP  write response   (completer -> originator)");
    $fdisplay(f, "#          RDRSP  read data beat   (completer -> originator)");
    $fdisplay(f, "#          CRD:x  credits for channel x given to its sender (+n = credits added)");
    $fdisplay(f, "#   P      port            VC  pool or vc<n>");
    $fdisplay(f, "#   TAG    request tag (hex). ODATA shows the tag of the write it belongs to.");
    $fdisplay(f, "#   CMD/STATUS  command name on REQ, response status on WRRSP / RDRSP");
    $fdisplay(f, "#   ADDR   request address (hex)   SIZE  request bytes = (ReqLen+1)*4");
    $fdisplay(f, "#   BEAT   REQ: data beats that follow; ODATA / RDRSP: offset/total beats");
    $fdisplay(f, "#   INFO   crd=n        sender's credits left for this channel/port/VC after the beat");
    $fdisplay(f, "#          last         last beat of the burst");
    $fdisplay(f, "#          lat=t req@t  response latency, and when the request was sent");
    $fdisplay(f, "#          src= dst=    source / destination accelerator IDs");
    $fdisplay(f, "#   Flags (start with !, find them all with: grep '!' upli_*.log)");
    $fdisplay(f, "#          !NO_CREDIT   beat sent with no credit left      !DUP_TAG   tag reused while outstanding");
    $fdisplay(f, "#          !NO_REQUEST  response with no matching request  !BEATS     wrong number of read beats");
    $fdisplay(f, "#          !LAST_EARLY / !NO_LAST  write data Last wrong   !DATA_ERROR  data error bit set");
    $fdisplay(f, "#          !WRRSP_FOR_READ / !RDRSP_FOR_WRITE  wrong response type for the request");
    $fdisplay(f, "#   +UPLI_TRACE_VERBOSE (make TRACE=2) adds a data= be= line under every data beat.");
    $fdisplay(f, "#   Each link ends with a Summary: counts, latency min/avg/max, outstanding tags,");
    $fdisplay(f, "#   credits left. Outstanding tags at the end = requests that never got a response.");
    $fdisplay(f, "#   Handy: grep ' A0 ' (one link)   grep -v CRD: (no credit lines)   grep ' 01a ' (one tag)");
    $fdisplay(f, "#");
    $fdisplay(f, "# LINKS IN THIS FILE");
  endfunction

  // column header: once per file, under the link legend, before the first line
  static protected bit hdr_done[string];
  protected function void header();
    if (hdr_done.exists(file_name)) return;
    hdr_done[file_name] = 1;
    $fdisplay(fd, "#");
    $fdisplay(fd, "#%13s  %-4s %-11s %1s %-5s %-4s %-14s %-15s %5s %-5s  %s",
              "TIME", "LINK", "CHAN", "P", "VC", "TAG", "CMD/STATUS", "ADDR", "SIZE", "BEAT", "INFO");
    $fdisplay(fd, "#----------------------------------------------------------------------------------------------------------------");
  endfunction

  // --------------------------------------------------------------------------
  // one log line
  protected function void put(string chan, int port, string vcp, string tag, string cmd,
                              string addr, string size, string beat, string info);
    if (fd == 0) return;
    header();
    $fdisplay(fd, "%14t  %-4s %-11s %1d %-5s %-4s %-14s %-15s %5s %-5s  %s",
              $realtime, link_name, chan, port, vcp, tag, cmd, addr, size, beat, info);
  endfunction

  protected function string vcp_s(bit pool, int vc);
    return pool ? "pool" : $sformatf("vc%0d", vc);
  endfunction

  protected function string cmd_s(upli_reqcmd_e c);
    string n = c.name();
    if (n == "") return $sformatf("CMD_0x%02h", c);
    if (n.len() > 9 && n.substr(0, 8) == "UPLI_CMD_") n = n.substr(9, n.len()-1);
    return n;
  endfunction

  protected function string status_s(int s);
    return (s == 0) ? "OKAY" : $sformatf("STATUS_0x%0h", s);
  endfunction

  // consume one credit; returns the "crd=" text
  protected function string consume(string chan, int port, bit pool, int vc);
    string k = $sformatf("%s p%0d %s", chan, port, vcp_s(pool, vc));
    if (!bal.exists(k)) bal[k] = 0;
    bal[k]--;
    if (bal[k] < 0) begin
      n_neg_crd++;
      return $sformatf("crd=%0d !NO_CREDIT", bal[k]);
    end
    return $sformatf("crd=%0d", bal[k]);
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

  protected function string data_s(bit [`UPLI_MAX_ORIG_DATA_WIDTH-1:0] d);
    return $sformatf("%0h", d);
  endfunction

  // --------------------------------------------------------------------------
  // analysis write: one item can carry one channel
  virtual function void write(ualink_upli_orignator_transaction t);
    int num[4];
    int vc[4];

    if (t.req_vld) log_req(t);
    if (t.orig_data_vld) log_odata(t);
    if (t.wr_rsp_vld) log_wrrsp(t);
    if (t.rd_rsp_vld) log_rdrsp(t);

    if (t.req_credit_vld != 0) begin
      num[0] = t.req_credit_port0_num; num[1] = t.req_credit_port1_num;
      num[2] = t.req_credit_port2_num; num[3] = t.req_credit_port3_num;
      vc[0]  = t.req_credit_port0_vc;  vc[1]  = t.req_credit_port1_vc;
      vc[2]  = t.req_credit_port2_vc;  vc[3]  = t.req_credit_port3_vc;
      log_credit("REQ", t.req_credit_vld, t.req_credit_pool, num, vc);
    end
    if (t.orig_data_credit_vld != 0) begin
      num[0] = t.orig_data_credit_port0_num; num[1] = t.orig_data_credit_port1_num;
      num[2] = t.orig_data_credit_port2_num; num[3] = t.orig_data_credit_port3_num;
      vc[0]  = t.orig_data_credit_port0_vc;  vc[1]  = t.orig_data_credit_port1_vc;
      vc[2]  = t.orig_data_credit_port2_vc;  vc[3]  = t.orig_data_credit_port3_vc;
      log_credit("ODATA", t.orig_data_credit_vld, t.orig_data_credit_pool, num, vc);
    end
    if (t.wr_rsp_credit_vld != 0) begin
      num[0] = t.wr_rsp_credit_port0_num; num[1] = t.wr_rsp_credit_port1_num;
      num[2] = t.wr_rsp_credit_port2_num; num[3] = t.wr_rsp_credit_port3_num;
      vc[0]  = t.wr_rsp_credit_port0_vc;  vc[1]  = t.wr_rsp_credit_port1_vc;
      vc[2]  = t.wr_rsp_credit_port2_vc;  vc[3]  = t.wr_rsp_credit_port3_vc;
      log_credit("WRRSP", t.wr_rsp_credit_vld, t.wr_rsp_credit_pool, num, vc);
    end
    if (t.rd_rsp_credit_vld != 0) begin
      num[0] = t.rd_rsp_credit_port0_num; num[1] = t.rd_rsp_credit_port1_num;
      num[2] = t.rd_rsp_credit_port2_num; num[3] = t.rd_rsp_credit_port3_num;
      vc[0]  = t.rd_rsp_credit_port0_vc;  vc[1]  = t.rd_rsp_credit_port1_vc;
      vc[2]  = t.rd_rsp_credit_port2_vc;  vc[3]  = t.rd_rsp_credit_port3_vc;
      log_credit("RDRSP", t.rd_rsp_credit_vld, t.rd_rsp_credit_pool, num, vc);
    end
  endfunction

  // --------------------------------------------------------------------------
  protected function void log_req(ualink_upli_orignator_transaction t);
    int    tag   = t.req_tag;
    bit    has_d = t.req_cmd[5];
    string c     = cmd_s(t.req_cmd);
    string info  = consume("REQ", t.req_port_id, t.req_pool, t.req_vc);
    int    beats = t.req_num_beats + 1;

    if (req_time.exists(tag)) begin
      info = {info, $sformatf(" !DUP_TAG (outstanding %s since %0t)", req_cmd_s[tag], req_time[tag])};
    end
    info = {info, $sformatf(" src=%0h dst=%0h", t.req_src_phys_acc_id, t.req_dst_phys_acc_id)};
    if (t.req_asi != 0) info = {info, $sformatf(" asi=%0h", t.req_asi)};

    put("REQ", t.req_port_id, vcp_s(t.req_pool, t.req_vc), $sformatf("%03h", tag), c,
        $sformatf("%015h", t.req_addr), $sformatf("%0d", (t.req_len + 1) * 4),
        has_d ? $sformatf("%0d", beats) : "-", info);

    req_time[tag]      = $realtime;
    req_cmd_s[tag]     = c;
    // Read and AtomicR are answered with RdRsp, everything else with WrRsp
    req_is_rd[tag]     = t.is_read_cmd() || (t.req_cmd == UPLI_CMD_ATOMIC_RETURN);
    rd_beats_seen[tag] = 0;
    n_cmd[c]++;

    if (has_d) begin
      wr_tag_q.push_back(tag);
      wr_left_q.push_back(beats);
      wr_total_q.push_back(beats);
      // beats sampled in this same cycle before the Req arrived
      while (held_q.size() > 0) log_odata(held_q.pop_front());
    end
  endfunction

  // --------------------------------------------------------------------------
  protected function void log_odata(ualink_upli_orignator_transaction t);
    string tag_s, beat_s, info;

    if (wr_tag_q.size() == 0) begin
      held_q.push_back(t);    // its Req is in this cycle too, logged next
      return;
    end
    tag_s  = $sformatf("%03h", wr_tag_q[0]);
    beat_s = $sformatf("%0d/%0d", t.orig_data_offset, wr_total_q[0]);
    info   = consume("ODATA", t.orig_data_port_id, t.orig_data_pool, t.orig_data_vc);
    if (t.orig_data_last)  info = {info, " last"};
    if (t.orig_data_error) info = {info, " !DATA_ERROR"};
    wr_left_q[0]--;
    if (t.orig_data_last && wr_left_q[0] != 0)
      info = {info, $sformatf(" !LAST_EARLY (%0d beats missing)", wr_left_q[0])};
    if (!t.orig_data_last && wr_left_q[0] == 0)
      info = {info, " !NO_LAST"};
    if (t.orig_data_last || wr_left_q[0] <= 0) begin
      void'(wr_tag_q.pop_front());
      void'(wr_left_q.pop_front());
      void'(wr_total_q.pop_front());
    end
    n_odata++;

    put("ODATA", t.orig_data_port_id, vcp_s(t.orig_data_pool, t.orig_data_vc), tag_s, "", "", "",
        beat_s, info);
    if (verbose && t.orig_data.size() > 0 && fd != 0)
      $fdisplay(fd, "%16s  data=%s be=%0h", "", data_s(t.orig_data[0]),
                (t.orig_data_byte_en.size() > 0) ? t.orig_data_byte_en[0] : '0);
  endfunction

  // --------------------------------------------------------------------------
  protected function void log_wrrsp(ualink_upli_orignator_transaction t);
    int    tag  = t.wr_rsp_tag;
    string info = consume("WRRSP", t.wr_rsp_port_id, t.wr_rsp_pool, t.wr_rsp_vc);
    string c    = "";

    n_wrrsp++;
    if (req_time.exists(tag)) begin
      realtime l = $realtime - req_time[tag];
      c = req_cmd_s[tag];
      if (req_is_rd[tag]) info = {info, " !WRRSP_FOR_READ"};
      info = {info, $sformatf(" lat=%0t req@%0t (%s)", l, req_time[tag], c)};
      latency(0, l);
      clear_tag(tag);
    end else begin
      n_unmatched++;
      info = {info, " !NO_REQUEST"};
    end
    put("WRRSP", t.wr_rsp_port_id, vcp_s(t.wr_rsp_pool, t.wr_rsp_vc), $sformatf("%03h", tag),
        status_s(t.wr_rsp_status), "", "", "1", info);
  endfunction

  // --------------------------------------------------------------------------
  protected function void log_rdrsp(ualink_upli_orignator_transaction t);
    int    tag   = t.rd_rsp_tag;
    int    beats = t.rd_rsp_num_beats + 1;
    string info  = consume("RDRSP", t.rd_rsp_port_id, t.rd_rsp_pool, t.rd_rsp_vc);

    n_rdrsp_beats++;
    if (t.rd_rsp_last)       info = {info, " last"};
    if (t.rd_rsp_data_error) info = {info, " !DATA_ERROR"};
    if (req_time.exists(tag)) begin
      rd_beats_seen[tag]++;
      if (!req_is_rd[tag]) info = {info, " !RDRSP_FOR_WRITE"};
      if (t.rd_rsp_last) begin
        realtime l = $realtime - req_time[tag];
        n_rdrsp++;
        if (rd_beats_seen[tag] != beats)
          info = {info, $sformatf(" !BEATS %0d of %0d", rd_beats_seen[tag], beats)};
        info = {info, $sformatf(" lat=%0t req@%0t (%s)", l, req_time[tag], req_cmd_s[tag])};
        latency(1, l);
        clear_tag(tag);
      end
    end else begin
      if (t.rd_rsp_last) n_rdrsp++;
      n_unmatched++;
      info = {info, " !NO_REQUEST"};
    end
    put("RDRSP", t.rd_rsp_port_id, vcp_s(t.rd_rsp_pool, t.rd_rsp_vc), $sformatf("%03h", tag),
        status_s(t.rd_rsp_status), "", "", $sformatf("%0d/%0d", t.rd_rsp_offset, beats), info);
    if (verbose && t.rd_rsp_data.size() > 0 && fd != 0)
      $fdisplay(fd, "%16s  data=%s", "", data_s(t.rd_rsp_data[0]));
  endfunction

  protected function void clear_tag(int tag);
    req_time.delete(tag);
    req_cmd_s.delete(tag);
    req_is_rd.delete(tag);
    rd_beats_seen.delete(tag);
  endfunction

  // --------------------------------------------------------------------------
  // credit update: one line per port that carries credits this cycle
  protected function void log_credit(string chan, bit [3:0] vld, bit [3:0] pool, int num[4], int vc[4]);
    for (int p = 0; p < 4; p++) begin
      if (vld[p]) begin
        string k = $sformatf("%s p%0d %s", chan, p, vcp_s(pool[p], vc[p]));
        if (!bal.exists(k)) bal[k] = 0;
        bal[k] += num[p] + 1;
        n_crd_upd++;
        put({"CRD:", chan}, p, vcp_s(pool[p], vc[p]), "", "", "", "", "",
            $sformatf("+%0d crd=%0d", num[p] + 1, bal[k]));
      end
    end
  endfunction

  // --------------------------------------------------------------------------
  virtual function void report_phase(uvm_phase phase);
    string s, k;
    int    t;
    super.report_phase(phase);
    if (fd == 0) return;

    $fdisplay(fd, "#");
    $fdisplay(fd, "# ==== Summary: link %s (%s) ====", link_name, link_desc);
    s = "";
    if (n_cmd.first(k)) do s = {s, $sformatf(" %s=%0d", k, n_cmd[k])}; while (n_cmd.next(k));
    $fdisplay(fd, "#   Requests     :%s", (s == "") ? " none" : s);
    $fdisplay(fd, "#   OrigData     : %0d beats", n_odata);
    $fdisplay(fd, "#   WrRsp        : %0d", n_wrrsp);
    $fdisplay(fd, "#   RdRsp        : %0d (%0d beats)", n_rdrsp, n_rdrsp_beats);
    $fdisplay(fd, "#   Credit updates: %0d", n_crd_upd);
    if (rd_lat_n > 0)
      $fdisplay(fd, "#   Read  latency: min %0t  avg %0t  max %0t  (%0d)",
                rd_lat_min, rd_lat_sum / rd_lat_n, rd_lat_max, rd_lat_n);
    if (wr_lat_n > 0)
      $fdisplay(fd, "#   Write latency: min %0t  avg %0t  max %0t  (%0d)",
                wr_lat_min, wr_lat_sum / wr_lat_n, wr_lat_max, wr_lat_n);
    if (req_time.num() == 0)
      $fdisplay(fd, "#   Outstanding  : none");
    else begin
      $fdisplay(fd, "#   Outstanding  : %0d request(s) without a response", req_time.num());
      if (req_time.first(t)) do
        $fdisplay(fd, "#     tag %03h %-14s sent %0t", t, req_cmd_s[t], req_time[t]);
      while (req_time.next(t));
    end
    if (wr_tag_q.size() > 0 || held_q.size() > 0)
      $fdisplay(fd, "#   Incomplete writes: %0d still waiting for data, %0d beats without a request",
                wr_tag_q.size(), held_q.size());
    if (n_unmatched > 0) $fdisplay(fd, "#   Responses with no matching request: %0d", n_unmatched);
    if (n_neg_crd > 0)   $fdisplay(fd, "#   Beats sent without a credit: %0d", n_neg_crd);
    s = "";
    if (bal.first(k)) do s = {s, $sformatf(" [%s]=%0d", k, bal[k])}; while (bal.next(k));
    $fdisplay(fd, "#   Credits left :%s", (s == "") ? " none" : s);

    if (req_time.num() > 0 || n_unmatched > 0 || n_neg_crd > 0)
      `uvm_info("UPLI_TRACE", $sformatf("link %s: %0d outstanding, %0d unmatched responses, %0d beats without credit (see %s)",
                link_name, req_time.num(), n_unmatched, n_neg_crd, file_name), UVM_LOW)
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

endclass : ualink_upli_txn_logger

`endif // UALINK_UPLI_TXN_LOGGER_SV
