`ifndef UALINK_DL_FLIT_LOGGER_SV
`define UALINK_DL_FLIT_LOGGER_SV

// ----------------------------------------------------------------------------
// Text log of the DL Flits of ONE direction, for example dl_from_acc00A_s0p0.log.
//
// It only listens, on ports that exist anyway:
//   sent_imp      <- tx_agent.dl_ap of the sender        every DL Flit as it is sent
//   arrived_imp   <- the PL (or its model), receive side  the same flit as it arrives
//   accepted_imp  <- rx_agent.rx_ctrl.good_ap of the receiver
//   snd_state_imp <- link_status_ap of the sender
//   rcv_state_imp <- link_status_ap of the receiver
// Call restart() together with ualink_dl_env.reinit().
//
// Every flit is printed, NOP Flits as well, when its fate is known and in the order of
// sending. There is no switch.
// The file starts with a HOW TO READ block and ends with a summary.
//
// ualink_dl_flit.id survives the link and a replay. The logger uses it to pair what was
// sent with what arrived, and a replay with the first transmission.
// ----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_dl_log_sent)
`uvm_analysis_imp_decl(_dl_log_arrived)
`uvm_analysis_imp_decl(_dl_log_accepted)
`uvm_analysis_imp_decl(_dl_log_snd_state)
`uvm_analysis_imp_decl(_dl_log_rcv_state)

// One line of the log: a DL Flit, or an event of the link (flit is null)
class ualink_dl_log_rec;
  ualink_dl_flit flit;            // as it was sent
  ualink_dl_flit rx_flit;         // as it arrived
  realtime       sent_t, arrived_t;
  string         kind;            // Payload, Replay, NOP, LinkState, Reset
  bit            is_nop;
  bit [8:0]      seq_no;          // the full number, also when the header has 3 bits of it
  string         result;          // "" = not known yet
  string         text;            // rest of the line, for events
  string         tl_s;            // TL Flits in it
  string         rows[$];         // payload, each row in the layout ROW
  string         problems[$];     // "** " lines
  string         infos[$];        // "-- " lines
endclass: ualink_dl_log_rec

class ualink_dl_flit_logger extends uvm_component;

  `uvm_component_utils(ualink_dl_flit_logger)

  uvm_analysis_imp_dl_log_sent      #(ualink_dl_flit,        ualink_dl_flit_logger) sent_imp;
  uvm_analysis_imp_dl_log_arrived   #(ualink_dl_flit,        ualink_dl_flit_logger) arrived_imp;
  uvm_analysis_imp_dl_log_accepted  #(ualink_dl_flit,        ualink_dl_flit_logger) accepted_imp;
  uvm_analysis_imp_dl_log_snd_state #(ualink_dl_link_status, ualink_dl_flit_logger) snd_state_imp;
  uvm_analysis_imp_dl_log_rcv_state #(ualink_dl_link_status, ualink_dl_flit_logger) rcv_state_imp;

  // ---- set by the environment before build_phase ----------------------------
  string       snd_name     = "DL-A";
  string       rcv_name     = "DL-B";
  string       file_name    = "dl_flits.log";
  int unsigned flit_time_ps = 6400;

  protected int fd;

  // ---- flits whose fate is not known yet, and lines behind them, oldest first
  protected ualink_dl_log_rec m_recs[$];

  // ---- sender ----------------------------------------------------------------
  protected bit [8:0]         m_last_seq = UALINK_DL_SEQ_DEFAULT;   // last new payload flit
  protected ualink_dl_log_rec m_first[int unsigned];                // first transmission, by flit id
  protected int unsigned      m_tl_no;                              // last TL Flit that started
  protected int               m_tl_left;                            // its sectors still to come

  // ---- receiver ----------------------------------------------------------------
  protected bit [8:0]         m_last_accepted = UALINK_DL_SEQ_DEFAULT;

  // ---- statistics ----------------------------------------------------------------
  int unsigned n_new, n_replayed, n_nop;
  int unsigned n_explicit, n_ack, n_request;
  int unsigned n_sectors;                                 // of the new payload flits, used by TL Flits
  int unsigned n_accepted, n_crc, n_dropped, n_lost, n_in_flight;
  int unsigned n_problems;
  protected realtime lat_min, lat_max, lat_sum;
  protected int unsigned lat_n;

  // Columns, modelled on a PCIe link log. ROW is the part that an entry has several of.
  localparam string FMT = "%-5s %13s %13s  %-9s %4s  %-9s %4s  %s  %-10s  %s";
  localparam string ROW = "%-11s %3s %3s %3s %-35s";

  function new(string name = "ualink_dl_flit_logger", uvm_component parent = null);
    super.new(name, parent);
    sent_imp      = new("sent_imp", this);
    arrived_imp   = new("arrived_imp", this);
    accepted_imp  = new("accepted_imp", this);
    snd_state_imp = new("snd_state_imp", this);
    rcv_state_imp = new("rcv_state_imp", this);
  endfunction

  // ==========================================================================
  // phases
  // ==========================================================================
  virtual function void start_of_simulation_phase(uvm_phase phase);
    super.start_of_simulation_phase(phase);
    fd = $fopen(file_name, "w");
    if (fd == 0) begin
      `uvm_warning("DL_LOG", {"cannot write ", file_name})
      return;
    end
    how_to_read();
  endfunction

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    end_all("the test ended");
    summary();
    `uvm_info("DL_LOG", $sformatf("%s -> %s: %0d DL Flits, %0d problem(s), see %s", snd_name, rcv_name,
                                  n_new + n_replayed + n_nop, n_problems, file_name), UVM_LOW)
  endfunction

  virtual function void final_phase(uvm_phase phase);
    super.final_phase(phase);
    if (fd != 0) $fclose(fd);
    fd = 0;
  endfunction

  // Reset of both endpoints: every number starts again.
  virtual function void restart();
    end_all("reset");
    clear_sender();
    m_last_accepted = UALINK_DL_SEQ_DEFAULT;
    add_event("Reset", "both DL endpoints and the link start again");
  endfunction

  protected function void clear_sender();
    m_last_seq = UALINK_DL_SEQ_DEFAULT;
    m_tl_left  = 0;
    m_first.delete();
  endfunction

  // ==========================================================================
  // HOW TO READ block
  // ==========================================================================
  protected function void how_to_read();
    string h, w;
    $fdisplay(fd, "##################################################################################################");
    $fdisplay(fd, "# UALink DL Flit log : %s   (%s -> %s)", file_name, snd_name, rcv_name);
    $fdisplay(fd, "##################################################################################################");
    $fdisplay(fd, "# HOW TO READ THIS LOG");
    $fdisplay(fd, "#   One entry = one 640-byte DL Flit from %s to %s, in the order of sending. The Acks and", snd_name, rcv_name);
    $fdisplay(fd, "#   Replay Requests in it are about the flits of the OTHER direction (the other dl_*.log).");
    $fdisplay(fd, "#");
    $fdisplay(fd, "#   Dir       sender->receiver");
    $fdisplay(fd, "#   Start     time in ns when the sender's DL gave the flit to the PL");
    $fdisplay(fd, "#   End       time in ns when it reached the receiver's DL");
    $fdisplay(fd, "#   Type      Payload   : carries TL Flits, sent for the first time");
    $fdisplay(fd, "#             Replay    : the same payload sent again after a Replay Request");
    $fdisplay(fd, "#             NOP       : no payload, fills the link and carries the Ack");
    $fdisplay(fd, "#             LinkState : change of the DL link state,  Reset : both ends restarted");
    $fdisplay(fd, "#   Seq       sequence number 1 to 511. A NOP Flit repeats the number of the last payload flit.");
    $fdisplay(fd, "#             511 is also the value before the first payload flit");
    $fdisplay(fd, "#   Header    Explicit  : the header has the full Seq and no Ack (at least every 7th flit)");
    $fdisplay(fd, "#             Ack       : acknowledges every flit of the other direction up to number Ack/Req");
    $fdisplay(fd, "#             ReplayReq : asks the other side to send again from number Ack/Req");
    $fdisplay(fd, "#             Ack and ReplayReq have only 3 bits of Seq in the header; the log shows all of it");
    $fdisplay(fd, "#   Ack/Req   number of the Ack or Replay Request");
    $fdisplay(fd, "#   TL Flits  row (H): the TL Flits in this DL Flit, row (D): the TL Flit of this row. The same");
    $fdisplay(fd, "#             numbers as FLIT in tl_*.log (they can differ after a link down or a reset). \"..\" at");
    $fdisplay(fd, "#             an end: that TL Flit starts in the DL Flit before, or goes on in the next one");
    $fdisplay(fd, "#   Seg       segment 0 to 4 of the DL Flit,  Idx = first dword of the row in the TL Flit, 0 to 15");
    $fdisplay(fd, "#   (H)       the 24 bits of the flit header, then the headers of segments 0 to 4, hex");
    $fdisplay(fd, "#   (D)       payload, 4 dwords per row, DW0 first, hex. (tl_*.log prints DW15 first)");
    $fdisplay(fd, "#             Sectors without a TL Flit are not used and not printed");
    $fdisplay(fd, "#   CRC       the CRC as it was sent, CRC0 (byte 636) on the right");
    $fdisplay(fd, "#   Status    ACCEPTED  : payload taken by the receiver");
    $fdisplay(fd, "#             OK        : NOP Flit arrived without a CRC error (also when the receiver ignored it)");
    $fdisplay(fd, "#             CRC ERROR : damaged on the link, thrown away");
    $fdisplay(fd, "#             DROPPED   : arrived well but not in order, thrown away. It comes again as a Replay");
    $fdisplay(fd, "#             LOST      : never arrived,  IN FLIGHT : still on the way at the end or at a reset");
    $fdisplay(fd, "#   ** ...    a problem with the entry above it. Find them all: grep -F '**' dl_*.log");
    $fdisplay(fd, "#   -- ...    information about the entry above it, not a problem");
    $fdisplay(fd, "#   Handy     grep -v NOP (no NOP Flits)   grep -E 'LinkState' (link up and down)");
    $fdisplay(fd, "#");
    w = $sformatf(ROW, "", "", "", "", "Flit Header, Segment Headers 0-4 (H)");
    h = $sformatf(FMT, "", "Start", "End", "", "Seq", "", "Ack/", w, "", "");
    $fdisplay(fd, "\n%s", h);
    w = $sformatf(ROW, "TL Flits", "Seg", "Idx", "", "Data (D)       (all values in hex)");
    h = $sformatf(FMT, "Dir", "Time(ns)", "Time(ns)", "Type", "Num", "Header", "Req", w, "CRC", "Status");
    $fdisplay(fd, "%s", h);
    h = "";
    repeat (150) h = {h, "-"};
    $fdisplay(fd, "%s", h);
  endfunction

  // ==========================================================================
  // helpers
  // ==========================================================================
  protected function string ns(realtime t);
    return $sformatf("%.3f", t / 1ns);
  endfunction

  protected function void problem(ualink_dl_log_rec r, string s);
    r.problems.push_back(s);
    n_problems++;
  endfunction

  protected function void add_event(string kind, string text);
    ualink_dl_log_rec r = new();
    r.sent_t = $realtime;
    r.kind   = kind;
    r.result = "-";
    r.text   = text;
    m_recs.push_back(r);
    print_known();
  endfunction

  protected function string header_s(ualink_dl_flit flit);
    ualink_dl_flit_hdr_t hdr = flit.get_hdr();
    case (hdr.op)
      UALINK_DL_OP_ORIGINAL, UALINK_DL_OP_REPLAY: return "Explicit";
      UALINK_DL_OP_ACK:                           return "Ack";
      UALINK_DL_OP_REQUEST:                       return "ReplayReq";
      default:                                    return $sformatf("op=%03b", hdr.op);
    endcase
  endfunction

  protected function string num_s(ualink_dl_flit flit);
    ualink_dl_cmd_hdr_t cmd = flit.get_cmd_hdr();
    return flit.is_command() ? $sformatf("%0d", cmd.ack_req_seq) : "-";
  endfunction

  protected function int unsigned diff_bytes(ualink_dl_flit a, ualink_dl_flit b);
    diff_bytes = 0;
    if (a.raw == b.raw) return 0;
    for (int i = 0; i < UALINK_DL_FLIT_BYTES; i++) if (a.raw[i] != b.raw[i]) diff_bytes++;
  endfunction

  // ==========================================================================
  // sender
  // ==========================================================================
  virtual function void write_dl_log_sent(ualink_dl_flit t);
    ualink_dl_log_rec    r = new();
    ualink_dl_flit_hdr_t hdr = t.get_hdr();
    ualink_dl_cmd_hdr_t  cmd = t.get_cmd_hdr();

    r.flit   = t;
    r.sent_t = $realtime;
    r.is_nop = !hdr.payload;
    if (r.is_nop) begin
      r.kind   = "NOP";
      r.seq_no = m_last_seq;
      n_nop++;
    end
    else if (m_first.exists(t.id)) begin
      ualink_dl_log_rec first = m_first[t.id];
      r.kind   = "Replay";
      r.seq_no = first.seq_no;
      r.tl_s   = first.tl_s;
      r.rows   = first.rows;
      r.infos.push_back($sformatf("first sent at %s ns", ns(first.sent_t)));
      if (!same_payload(t, first.flit))
        problem(r, "REPLAY DATA: the payload is not the one of the first transmission, which is shown here");
      n_replayed++;
    end
    else begin
      m_last_seq = ualink_dl_next_seq(m_last_seq);
      r.kind     = "Payload";
      r.seq_no   = m_last_seq;
      read_payload(r);
      m_first[t.id] = r;
      if (t.id >= UALINK_DL_SEQ_MAX) m_first.delete(t.id - UALINK_DL_SEQ_MAX);   // acknowledged long ago
      n_new++;
    end

    if (t.is_command()) begin
      if (hdr.op == UALINK_DL_OP_ACK) n_ack++;
      else begin
        n_request++;
        r.infos.push_back($sformatf("%s asks %s to send again from number %0d", snd_name, rcv_name, cmd.ack_req_seq));
      end
      if (cmd.seq_lo != r.seq_no[2:0])
        problem(r, $sformatf("SEQUENCE: the header has seq_lo %0d, number %0d needs %0d", cmd.seq_lo, r.seq_no, r.seq_no[2:0]));
    end
    else begin
      n_explicit++;
      if (hdr.seq_no != r.seq_no)
        problem(r, $sformatf("SEQUENCE: the header has number %0d instead of %0d", hdr.seq_no, r.seq_no));
    end
    m_recs.push_back(r);
    print_known();
  endfunction

  // Everything but the flit header and the CRC, which are new in a replay
  protected function bit same_payload(ualink_dl_flit a, ualink_dl_flit b);
    for (int i = 0; i < UALINK_DL_CRC_OFFSET; i++)
      if (!(i inside {[UALINK_DL_HDR_OFFSET : UALINK_DL_HDR_OFFSET + 2]}) && a.raw[i] != b.raw[i]) return 0;
    return 1;
  endfunction

  // Which TL Flits are in the payload (spec 6.3.4), the same way as ualink_dl_unpacker
  protected function void read_payload(ualink_dl_log_rec r);
    ualink_dl_seg_hdr_t hdr;
    int                 used;
    int unsigned        first_tl;
    bit                 carry_in = (m_tl_left > 0);
    bit                 full, any;

    first_tl = carry_in ? m_tl_no : m_tl_no + 1;
    any      = carry_in;
    for (int seg = 0; seg < UALINK_DL_SEGMENTS; seg++) begin
      hdr  = r.flit.get_seg_hdr(seg);
      used = 0;
      if (hdr.alt_sector) begin
        r.infos.push_back($sformatf("segment %0d: DL message 0x%08h", seg, r.flit.get_sector(ualink_dl_seg_first(seg))));
        used = 1;
      end
      add_sectors(r, seg, used);
      full = (used >= UALINK_DL_HALF_SEGMENT);
      if (hdr.tl0_present) start_tl(r, seg, used);
      else if (!full)      used = UALINK_DL_HALF_SEGMENT;
      if (hdr.tl1_present) start_tl(r, seg, used);
      any |= hdr.tl0_present | hdr.tl1_present;
    end
    if (any) begin
      r.tl_s = $sformatf("%0d", first_tl);
      if (first_tl != m_tl_no) r.tl_s = $sformatf("%0d-%0d", first_tl, m_tl_no);
      if (carry_in)            r.tl_s = {"..", r.tl_s};
      if (m_tl_left > 0)       r.tl_s = {r.tl_s, ".."};
    end
    else begin
      r.tl_s = "none";
      problem(r, "EMPTY: a payload flit without a TL Flit");
    end
  endfunction

  protected function void start_tl(ualink_dl_log_rec r, int seg, ref int used);
    if (m_tl_left > 0 || used >= ualink_dl_seg_sectors(seg))
      problem(r, $sformatf("SEGMENT: segment %0d starts a TL Flit but has no free sector", seg));
    m_tl_no++;
    m_tl_left = UALINK_DL_TL_SECTORS;
    add_sectors(r, seg, used);
  endfunction

  protected function void add_row(ualink_dl_log_rec r, int seg, int idx, string data);
    r.rows.push_back($sformatf(ROW, $sformatf("%0d", m_tl_no), $sformatf("%0d", seg), $sformatf("%0d", idx), "(D)", data));
  endfunction

  // Takes sectors of the current TL Flit until it or the segment ends.
  protected function void add_sectors(ualink_dl_log_rec r, int seg, ref int used);
    string s     = "";
    int    n_row = 0;
    int    idx   = 0;
    while (m_tl_left > 0 && used < ualink_dl_seg_sectors(seg)) begin
      if (n_row == 0) begin
        s   = "";
        idx = UALINK_DL_TL_SECTORS - m_tl_left;
      end
      if (n_row > 0) s = {s, " "};
      s = {s, $sformatf("%08h", r.flit.get_sector(ualink_dl_seg_first(seg) + used))};
      used++;
      m_tl_left--;
      n_sectors++;
      n_row++;
      if (n_row == 4) begin
        add_row(r, seg, idx, s);
        n_row = 0;
      end
    end
    if (n_row > 0) begin
      repeat (4 - n_row) s = {s, "   ----  "};
      add_row(r, seg, idx, s);
    end
  endfunction

  // ==========================================================================
  // receiver
  // ==========================================================================
  virtual function void write_dl_log_arrived(ualink_dl_flit t);
    int               best = -1;
    int unsigned      diff, best_diff;
    ualink_dl_log_rec r;

    // The flit that was sent: the same id, and the fewest wrong bytes
    foreach (m_recs[i]) begin
      if (m_recs[i].flit == null || m_recs[i].result != "" || m_recs[i].rx_flit != null) continue;
      if (m_recs[i].flit.id != t.id) continue;
      diff = diff_bytes(m_recs[i].flit, t);
      if (best < 0 || diff < best_diff) begin
        best      = i;
        best_diff = diff;
      end
      if (diff == 0) break;
    end
    if (best < 0) begin
      add_event("NotSent", {"** a flit arrived that was not sent: ", t.convert2string()});
      n_problems++;
      return;
    end

    // The link keeps the order, so older flits do not arrive any more.
    for (int i = 0; i < best; i++)
      if (m_recs[i].flit != null && m_recs[i].result == "" && m_recs[i].rx_flit == null) begin
        m_recs[i].result = "LOST";
        problem(m_recs[i], "LOST: the flit never arrived");
        n_lost++;
      end

    r           = m_recs[best];
    r.rx_flit   = t;
    r.arrived_t = $realtime;
    add_latency(r.arrived_t - r.sent_t);
    if (t.get_crc() != t.calc_crc()) begin
      r.result = "CRC ERROR";
      problem(r, {"CRC ERROR: ", changes_s(r.flit, t)});
      n_crc++;
    end
    else begin
      if (best_diff != 0) problem(r, {"CHANGED, but the CRC is right: ", changes_s(r.flit, t)});
      if (r.is_nop) r.result = "OK";       // else: wait for write_dl_log_accepted()
    end
    print_known();
  endfunction

  protected function string changes_s(ualink_dl_flit a, ualink_dl_flit b);
    int unsigned n = 0;
    changes_s = "";
    for (int i = 0; i < UALINK_DL_FLIT_BYTES; i++) begin
      if (a.raw[i] == b.raw[i]) continue;
      n++;
      if (n > 4) continue;
      if (n > 1) changes_s = {changes_s, ", "};
      changes_s = {changes_s, $sformatf("byte %0d sent %02h received %02h", i, a.raw[i], b.raw[i])};
    end
    if (n > 4)  changes_s = {changes_s, $sformatf(" and %0d more", n - 4)};
    if (n == 0) changes_s = "sent with a wrong CRC";
  endfunction

  protected function void add_latency(realtime l);
    if (lat_n == 0 || l < lat_min) lat_min = l;
    if (lat_n == 0 || l > lat_max) lat_max = l;
    lat_sum += l;
    lat_n++;
  endfunction

  virtual function void write_dl_log_accepted(ualink_dl_flit t);
    foreach (m_recs[i]) begin
      if (m_recs[i].rx_flit == null || m_recs[i].result != "" || m_recs[i].flit.id != t.id) continue;
      m_recs[i].result = "ACCEPTED";
      m_last_accepted  = m_recs[i].seq_no;
      n_accepted++;
      break;
    end
    print_known();
  endfunction

  // The receiver looks at a flit in the first flit time after it arrived. What it did
  // not accept by then is dropped.
  protected function void find_dropped();
    foreach (m_recs[i]) begin
      if (m_recs[i].rx_flit == null || m_recs[i].result != "") continue;
      if ($realtime - m_recs[i].arrived_t <= 2 * flit_time_ps * 1ps) break;
      m_recs[i].result = "DROPPED";
      m_recs[i].infos.push_back($sformatf("%s waits for number %0d", rcv_name, ualink_dl_next_seq(m_last_accepted)));
      n_dropped++;
    end
  endfunction

  // ==========================================================================
  // link state
  // ==========================================================================
  virtual function void write_dl_log_snd_state(ualink_dl_link_status t);
    add_state(snd_name, t);
    if (is_down(t)) clear_sender();
  endfunction

  virtual function void write_dl_log_rcv_state(ualink_dl_link_status t);
    add_state(rcv_name, t);
    if (is_down(t)) m_last_accepted = UALINK_DL_SEQ_DEFAULT;
  endfunction

  protected function bit is_down(ualink_dl_link_status t);
    return t.from_state inside {UALINK_DL_NOP, UALINK_DL_UP} && t.to_state inside {UALINK_DL_FAULT, UALINK_DL_IDLE};
  endfunction

  protected function string short_s(string s, string prefix);
    return s.substr(prefix.len(), s.len() - 1);
  endfunction

  protected function void add_state(string who, ualink_dl_link_status t);
    string s = $sformatf("%s: %s -> %s, %s", who, short_s(t.from_state.name(), "UALINK_DL_"),
                         short_s(t.to_state.name(), "UALINK_DL_"), short_s(t.reason.name(), "UALINK_DL_WHY_"));
    if (t.n_lost > 0) s = {s, $sformatf(", %0d accepted TL Flits not acknowledged", t.n_lost)};
    add_event("LinkState", s);
  endfunction

  // ==========================================================================
  // printing
  // ==========================================================================
  // Prints from the oldest entry up to the first one whose fate is not known yet.
  protected function void print_known();
    find_dropped();
    while (m_recs.size() > 0 && m_recs[0].result != "") print_rec(m_recs.pop_front());
  endfunction

  // Nothing that is still on the way will arrive.
  protected function void end_all(string why);
    foreach (m_recs[i]) begin
      if (m_recs[i].result != "") continue;
      m_recs[i].result = "IN FLIGHT";
      if (!m_recs[i].is_nop) begin
        if (m_recs[i].rx_flit == null) m_recs[i].infos.push_back({why, " before it arrived"});
        else                           m_recs[i].infos.push_back({why, " before the receiver looked at it"});
      end
      n_in_flight++;
    end
    print_known();
  endfunction

  protected function void print_rec(ualink_dl_log_rec r);
    if (r.flit == null) begin
      if (fd != 0) $fdisplay(fd, "%-5s %13s %13s  %-9s %s", snd_dir(), ns(r.sent_t), "", r.kind, r.text);
      return;
    end
    print_line(r);
    if (fd == 0) return;
    foreach (r.problems[i]) $fdisplay(fd, "     ** %s", r.problems[i]);
    foreach (r.infos[i])    $fdisplay(fd, "     -- %s", r.infos[i]);
    if (r.rows.size() + r.problems.size() + r.infos.size() > 0) $fdisplay(fd, "");
  endfunction

  protected function string snd_dir();
    return {snd_name.substr(3, snd_name.len() - 1), "->", rcv_name.substr(3, rcv_name.len() - 1)};
  endfunction

  protected function void print_line(ualink_dl_log_rec r);
    string end_s = "-", line, row;
    if (fd == 0) return;
    if (r.rx_flit != null) end_s = ns(r.arrived_t);
    row  = $sformatf(ROW, r.tl_s, "", "", "(H)", raw_headers_s(r.flit));
    line = $sformatf(FMT, snd_dir(), ns(r.sent_t), end_s, r.kind, $sformatf("%0d", r.seq_no), header_s(r.flit), num_s(r.flit), row,
                     $sformatf("0x%08h", r.flit.get_crc()), r.result);
    $fdisplay(fd, "%s", line);
    foreach (r.rows[i]) begin
      line = $sformatf(FMT, "", "", "", "", "", "", "", r.rows[i], "", "");
      $fdisplay(fd, "%s", line);
    end
  endfunction

  protected function string raw_headers_s(ualink_dl_flit flit);
    raw_headers_s = $sformatf("%06h  ", flit.get_hdr());
    for (int seg = 0; seg < UALINK_DL_SEGMENTS; seg++) raw_headers_s = {raw_headers_s, $sformatf(" %02h", flit.get_seg_hdr(seg))};
  endfunction

  protected function void summary();
    if (fd == 0) return;
    $fdisplay(fd, "");
    $fdisplay(fd, "+==============================================================================");
    $fdisplay(fd, "| Summary  %s -> %s", snd_name, rcv_name);
    $fdisplay(fd, "+------------------------------------------------------------------------------");
    $fdisplay(fd, "| DL Flits sent     : %0d payload, %0d replayed, %0d NOP", n_new, n_replayed, n_nop);
    $fdisplay(fd, "| Headers           : %0d Explicit, %0d Ack, %0d Replay Request", n_explicit, n_ack, n_request);
    $fdisplay(fd, "| TL Flits          : %0d started", m_tl_no);
    if (n_new > 0)
      $fdisplay(fd, "| Payload used      : %0.1f %% of the sectors in the payload flits", 100.0 * n_sectors / (n_new * UALINK_DL_SECTORS));
    $fdisplay(fd, "| Payload arrived   : %0d accepted, %0d dropped", n_accepted, n_dropped);
    $fdisplay(fd, "| CRC errors        : %0d", n_crc);
    $fdisplay(fd, "| Lost              : %0d", n_lost);
    $fdisplay(fd, "| In flight         : %0d at the end or at a reset", n_in_flight);
    if (lat_n > 0)
      $fdisplay(fd, "| Link latency (ns) : min %s  avg %s  max %s  over %0d", ns(lat_min), ns(lat_sum / lat_n), ns(lat_max), lat_n);
    $fdisplay(fd, "| Problems (**)     : %0d", n_problems);
    $fdisplay(fd, "+==============================================================================");
  endfunction

endclass: ualink_dl_flit_logger

`endif // UALINK_DL_FLIT_LOGGER_SV
