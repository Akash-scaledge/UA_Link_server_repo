`ifndef UALINK_TL_CREDIT_MGR_SV
`define UALINK_TL_CREDIT_MGR_SV

// ----------------------------------------------------------------------------
// ualink_tl_credit_mgr : TL flow control of one TL (spec 5.8, 5.9.6)
//
//   Sender side (credits the PEER gave us)
//     avail[class][kind]    usable now
//     total[class][kind]    received up to Initial Credit Release Complete
//   Receiver side (credits WE gave the peer)
//     init_pend             initial credits still to be sent
//     held                  buffers in use: packet received, not yet out on UPLI
//     ret_pend              credits of freed buffers, to be returned
//   A request or response takes 1 CMD credit and 1 data credit per 64-byte beat, all
//   of the same kind (data inherits Pool and VC). Byte enables need no credit.
//   Flow control FLITs and messages never need a credit.
// ----------------------------------------------------------------------------
class ualink_tl_credit_mgr extends uvm_component;

  `uvm_component_utils(ualink_tl_credit_mgr)

  typedef int tl_credit_table_t[`TL_CRD_NUM][`TL_CRD_KINDS];

  ualink_tl_config cfg;

  tl_credit_table_t avail, total;                  // sender side
  tl_credit_table_t init_pend, held, ret_pend;     // receiver side
  bit peer_init_done;      // the peer's release is complete: we may send
  bit init_done_sent;      // our release is complete: the peer may send

  protected int dly_cls[$], dly_kind[$], dly_num[$], dly_cnt[$];

  // statistics
  int unsigned n_req_stall, n_rsp_stall;           // clocks a packet waited for credits
  int unsigned n_fc_flits;
  int unsigned max_held[`TL_CRD_NUM];

  function new(string name = "ualink_tl_credit_mgr", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  static function string cls_s(int c);
    tl_credit_class_e e = tl_credit_class_e'(c);
    return e.name();
  endfunction

  static function string kind_s(int k);
    if (k == `TL_CRD_POOL) return "Pool";
    return $sformatf("VC%0d", k);
  endfunction

  // after reset neither TL has any credit (spec 5.8)
  virtual function void reset();
    for (int c = 0; c < `TL_CRD_NUM; c++)
      for (int k = 0; k < `TL_CRD_KINDS; k++) begin
        avail[c][k] = 0;  total[c][k] = 0;  held[c][k] = 0;  ret_pend[c][k] = 0;
        init_pend[c][k] = cfg.init_credits[c][k];
      end
    peer_init_done = 0;
    init_done_sent = 0;
    dly_cls.delete();  dly_kind.delete();  dly_num.delete();  dly_cnt.delete();
  endfunction

  // ==========================================================================
  // sender side
  // ==========================================================================
  // Takes all credits p needs and sets its Pool bit, or takes nothing and returns 0.
  // VC credits are used first, because Pool credits fit every VC.
  virtual function bit take(ualink_tl_packet p);
    int c  = p.is_rsp() ? TL_CRD_RSP_CMD : TL_CRD_REQ_CMD;
    int nb = p.data_beats();
    int k  = p.vchan();
    if (!peer_init_done) return 0;
    if (avail[c][k] < 1 || avail[c+2][k] < nb) k = `TL_CRD_POOL;
    if (avail[c][k] < 1 || avail[c+2][k] < nb) begin
      if (p.is_rsp()) n_rsp_stall++;
      else            n_req_stall++;
      return 0;
    end
    avail[c][k]   -= 1;
    avail[c+2][k] -= nb;
    p.set_pool(k == `TL_CRD_POOL);
    return 1;
  endfunction

  protected virtual function void add_avail(int c, bit is_vc, bit [1:0] vc, int n);
    int k = is_vc ? int'(vc) : `TL_CRD_POOL;
    if (n == 0) return;
    avail[c][k] += n;
    if (!peer_init_done) total[c][k] += n;
    else if (avail[c][k] > total[c][k])
      `uvm_error("TL_FC", $sformatf("%s %s: %0d credits after a return, but only %0d were released at initialization",
                 cls_s(c), kind_s(k), avail[c][k], total[c][k]))
  endfunction

  // Flow Control field received from the peer
  virtual function void on_fc(tl_fc_field_t f);
    add_avail(TL_CRD_REQ_CMD,  f.req_cmd[5],  f.req_cmd[4:3],  f.req_cmd[2:0]);
    add_avail(TL_CRD_RSP_CMD,  f.rsp_cmd[5],  f.rsp_cmd[4:3],  f.rsp_cmd[2:0]);
    add_avail(TL_CRD_REQ_DATA, f.req_data[7], f.req_data[6:5], f.req_data[4:0]);
    add_avail(TL_CRD_RSP_DATA, f.rsp_data[7], f.rsp_data[6:5], f.rsp_data[4:0]);
  endfunction

  // Initial Credit Release Complete message received from the peer
  virtual function void on_init_done(bit shared_data_buffer);
    if (peer_init_done)
      `uvm_error("TL_FC", "second Initial Credit Release Complete message without a reset")
    if (shared_data_buffer)
      `uvm_error("TL_FC", "the peer announces Shared Data Buffer mode, which is not supported")
    peer_init_done = 1;
    `uvm_info("TL_FC", {"peer credits: ", table_s(total)}, UVM_MEDIUM)
  endfunction

  // ==========================================================================
  // receiver side
  // ==========================================================================
  virtual function void on_rx_packet(ualink_tl_packet p);
    int c = p.is_rsp() ? TL_CRD_RSP_CMD : TL_CRD_REQ_CMD;
    int k = p.pool() ? `TL_CRD_POOL : int'(p.vchan());
    int h;
    if (!init_done_sent)
      `uvm_error("TL_FC", {"packet received before our initial credit release was complete: ", p.convert2string()})
    held[c][k]   += 1;
    held[c+2][k] += p.data_beats();
    if (held[c][k] > cfg.init_credits[c][k] || held[c+2][k] > cfg.init_credits[c+2][k])
      `uvm_error("TL_FC", $sformatf("receive buffer overrun, %s credits: %0d %s (released %0d), %0d %s (released %0d) after %s",
                 kind_s(k), held[c][k], cls_s(c), cfg.init_credits[c][k],
                 held[c+2][k], cls_s(c+2), cfg.init_credits[c+2][k], p.convert2string()))
    h = 0; for (int i = 0; i < `TL_CRD_KINDS; i++) h += held[c][i];
    if (h > max_held[c]) max_held[c] = h;
    h = 0; for (int i = 0; i < `TL_CRD_KINDS; i++) h += held[c+2][i];
    if (h > max_held[c+2]) max_held[c+2] = h;
  endfunction

  // p left the receive buffers: its credits go back, as the kind it came with
  virtual function void release_packet(ualink_tl_packet p);
    int c = p.is_rsp() ? TL_CRD_RSP_CMD : TL_CRD_REQ_CMD;
    int k = p.pool() ? `TL_CRD_POOL : int'(p.vchan());
    int nb = p.data_beats();
    held[c][k]   -= 1;
    held[c+2][k] -= nb;
    if (held[c][k] < 0 || held[c+2][k] < 0)
      `uvm_error("TL_FC", {"more buffers freed than were in use, by ", p.convert2string()})
    if (cfg.drop_returns > 0) cfg.drop_returns--;
    else                      give_back(c, k, 1);
    give_back(c + 2, k, nb);
  endfunction

  protected function void give_back(int c, int k, int n);
    if (n == 0) return;
    if (cfg.credit_return_delay == 0) ret_pend[c][k] += n;
    else begin
      dly_cls.push_back(c);  dly_kind.push_back(k);  dly_num.push_back(n);
      dly_cnt.push_back(cfg.credit_return_delay);
    end
  endfunction

  // one clock
  virtual function void tick();
    int c, k, n;
    foreach (dly_cnt[i]) dly_cnt[i]--;
    while (dly_cnt.size() > 0 && dly_cnt[0] <= 0) begin
      c = dly_cls.pop_front();
      k = dly_kind.pop_front();
      n = dly_num.pop_front();
      void'(dly_cnt.pop_front());
      ret_pend[c][k] += n;
    end
  endfunction

  // Moves as many credits as fit from pend into one control half-flit. Each kind has
  // its own sector (Pool: 0, VC v: v+1), so no class gives credits of one kind twice
  // in a half-flit (spec 5.1.1). Returns 0 if there was nothing to send.
  protected function bit build_fc(ref tl_credit_table_t pend, input bit use_hold, output logic [255:0] half);
    tl_fc_field_t f;
    int  n[`TL_CRD_NUM];
    bit  is_vc;
    bit [1:0] vc;
    build_fc = 0;
    half = '0;
    for (int k = 0; k < `TL_CRD_KINDS; k++) begin
      f = '0;
      is_vc = (k != `TL_CRD_POOL);
      vc    = is_vc ? k : 0;
      for (int c = 0; c < `TL_CRD_NUM; c++) begin
        n[c] = pend[c][k];
        if (use_hold && cfg.hold_return[c]) n[c] = 0;
        if (n[c] > ((c < 2) ? 7 : 31)) n[c] = (c < 2) ? 7 : 31;
        pend[c][k] -= n[c];
        if (n[c] > 0) build_fc = 1;
      end
      if (n[0] > 0) f.req_cmd  = {is_vc, vc, 3'(n[0])};
      if (n[1] > 0) f.rsp_cmd  = {is_vc, vc, 3'(n[1])};
      if (n[2] > 0) f.req_data = {is_vc, vc, 5'(n[2])};
      if (n[3] > 0) f.rsp_data = {is_vc, vc, 5'(n[3])};
      half[32 * (is_vc ? k + 1 : 0) +: 32] = f;
    end
  endfunction

  // Next FLIT flow control wants to send, if any: initial credits, then the Initial
  // Credit Release Complete message, then returned credits.
  virtual function bit next_flit(output logic [255:0] lower, output bit lower_is_msg);
    lower_is_msg = 0;
    if (!init_done_sent) begin
      if (!build_fc(init_pend, 0, lower)) begin
        lower = ualink_tl_control_codec::encode_msg(ualink_tl_control_codec::MSG_INIT_DONE);
        lower_is_msg   = 1;
        init_done_sent = 1;
      end
      n_fc_flits++;
      return 1;
    end
    if (!build_fc(ret_pend, 1, lower)) return 0;
    n_fc_flits++;
    return 1;
  endfunction

  // ==========================================================================
  // checks and reports
  // ==========================================================================
  // Credits of one direction must add up: what the sender has + what the receiver
  // still holds = what the receiver released. Only true with no FLIT on the way.
  static function string check_balance(ualink_tl_credit_mgr snd, ualink_tl_credit_mgr rcv);
    int n;
    check_balance = "";
    for (int c = 0; c < `TL_CRD_NUM; c++)
      for (int k = 0; k < `TL_CRD_KINDS; k++) begin
        n = snd.avail[c][k] + rcv.init_pend[c][k] + rcv.held[c][k] + rcv.ret_pend[c][k];
        foreach (rcv.dly_cls[i]) if (rcv.dly_cls[i] == c && rcv.dly_kind[i] == k) n += rcv.dly_num[i];
        if (n != int'(rcv.cfg.init_credits[c][k]))
          check_balance = {check_balance, $sformatf(" %s %s: %0d credits exist, %0d were released.",
                           cls_s(c), kind_s(k), n, rcv.cfg.init_credits[c][k])};
      end
  endfunction

  // 1 = every credit the peer released is back here
  virtual function bit all_credits_back();
    if (!peer_init_done) return 0;
    for (int c = 0; c < `TL_CRD_NUM; c++)
      for (int k = 0; k < `TL_CRD_KINDS; k++)
        if (avail[c][k] != total[c][k]) return 0;
    return 1;
  endfunction

  static function string table_s(tl_credit_table_t t);
    table_s = "";
    for (int c = 0; c < `TL_CRD_NUM; c++) begin
      if (c > 0) table_s = {table_s, ", "};
      table_s = {table_s, cls_s(c), " ="};
      for (int k = 0; k < `TL_CRD_KINDS; k++)
        if (t[c][k] != 0 || k == `TL_CRD_POOL) table_s = {table_s, $sformatf(" %s:%0d", kind_s(k), t[c][k])};
    end
  endfunction

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    if (cfg != null && cfg.fc_enable)
      `uvm_info("TL_FC", $sformatf("%0d flow control FLIT(s) sent; waited for credits: requests %0d clock(s), responses %0d; most buffers in use: %0d req, %0d rsp, %0d req data, %0d rsp data",
                n_fc_flits, n_req_stall, n_rsp_stall, max_held[0], max_held[1], max_held[2], max_held[3]), UVM_LOW)
  endfunction

endclass: ualink_tl_credit_mgr

`endif // UALINK_TL_CREDIT_MGR_SV
