`ifndef UALINK_TL_UPLI_ADAPTER_SV
`define UALINK_TL_UPLI_ADAPTER_SV

`uvm_analysis_imp_decl(_tl_upli_req)
`uvm_analysis_imp_decl(_tl_upli_rsp)
`uvm_analysis_imp_decl(_tl_orig_mon)
`uvm_analysis_imp_decl(_tl_comp_mon)

// ----------------------------------------------------------------------------
// ualink_tl_tx_adapter : UPLI -> TL
//   req_export : complete Requests received by the TL's completer
//   rsp_export : complete responses received by the TL's originator
//   The adapters of all ports are connected to the same agents; each takes only what is on
//   its own port, port_id.
//   The adapters of all ports are connected to the same agents; each takes only what is on
//   its own port, port_id.
// ----------------------------------------------------------------------------
class ualink_tl_tx_adapter extends uvm_component;

  `uvm_component_utils(ualink_tl_tx_adapter)

  uvm_analysis_imp_tl_upli_req #(ualink_upli_completer_transaction, ualink_tl_tx_adapter) req_export;
  uvm_analysis_imp_tl_upli_rsp #(ualink_upli_orignator_transaction, ualink_tl_tx_adapter) rsp_export;

  ualink_tl_core core;
  bit [1:0]      port_id = 0;     // UPLI port of core

  function new(string name = "ualink_tl_tx_adapter", uvm_component parent = null);
    super.new(name, parent);
    req_export = new("req_export", this);
    rsp_export = new("rsp_export", this);
  endfunction

  virtual function void write_tl_upli_req(ualink_upli_completer_transaction t);
    ualink_tl_packet p;
    if (t.req_port_id != port_id) return;
    p = ualink_tl_packet::type_id::create("tx_req");
    p.kind         = TL_PKT_REQ;
    p.req.cmd      = t.req_cmd;
    p.req.vchan    = t.req_vc;
    p.req.asi      = t.req_asi;
    p.req.tag      = t.req_tag;
    p.req.attr     = t.req_attr;
    p.req.len      = t.req_len;
    p.req.metadata = t.req_meta_data;
    p.req.addr     = t.req_addr[56:2];
    p.req.srcaccid = t.req_src_phys_acc_id;
    p.req.dstaccid = t.req_dst_phys_acc_id;
    p.req.numbeats = t.req_num_beats;
    if (!ualink_tl_control_codec::cmd_supported(p.req.cmd)) begin
      `uvm_error("TL_ADAPTER", {"command not supported by the TL, request dropped: ", p.convert2string()})
      return;
    end
    if (t.req_addr[1:0] != 0)
      `uvm_error("TL_ADAPTER", {"ReqAddr[1:0] is not 0 and cannot be sent: ", p.convert2string()})
    p.data = t.orig_data;
    p.be   = t.orig_data_byte_en;
    if (p.data.size() != p.data_beats()) begin
      `uvm_error("TL_ADAPTER", $sformatf("request with %0d data beat(s) dropped: %s", p.data.size(), p.convert2string()))
      return;
    end
    if (p.req.cmd == TL_WR_FULL)
      foreach (p.be[b]) if (p.be[b] != '1)
        `uvm_error("TL_ADAPTER", {"WriteFull with a byte enable at 0; the TL does not send them: ", p.convert2string()})
    if (p.data_beats() > 0) p.poison = poison_of(t.orig_data_error, t.orig_data_beat_err, p.data_beats());
    core.tx_transactor.put(p);
  endfunction

  virtual function void write_tl_upli_rsp(ualink_upli_orignator_transaction t);
    ualink_tl_packet p;
    if (t.wr_rsp_vld && t.wr_rsp_port_id == port_id) begin
      p = ualink_tl_packet::type_id::create("tx_wr_rsp");
      p.kind         = TL_PKT_RSP;
      p.rsp.rd_wr    = 0;
      p.rsp.vchan    = t.wr_rsp_vc;
      p.rsp.tag      = t.wr_rsp_tag;
      p.rsp.status   = t.wr_rsp_status;
      p.rsp.srcaccid = t.wr_rsp_src_phys_acc_id;
      p.rsp.dstaccid = t.wr_rsp_dst_phys_acc_id;
      core.tx_transactor.put(p);
    end
    if (t.rd_rsp_vld && t.rd_rsp_port_id == port_id) begin
      p = ualink_tl_packet::type_id::create("tx_rd_rsp");
      if (!(t.rd_rsp_data.size() inside {[1:4]})) begin
        `uvm_error("TL_ADAPTER", $sformatf("RdRsp Tag=0x%0h with %0d data beat(s) dropped", t.rd_rsp_tag, t.rd_rsp_data.size()))
        return;
      end
      p.kind         = TL_PKT_RSP;
      p.rsp.rd_wr    = 1;
      p.rsp.vchan    = t.rd_rsp_vc;
      p.rsp.tag      = t.rd_rsp_tag;
      p.rsp.len      = t.rd_rsp_data.size() - 1;
      p.rsp.last     = 1;                        // the whole burst is in this response
      p.rsp.status   = t.rd_rsp_status;
      p.rsp.srcaccid = t.rd_rsp_src_phys_acc_id;
      p.rsp.dstaccid = t.rd_rsp_dst_phys_acc_id;
      foreach (t.rd_rsp_data[b]) p.data.push_back(t.rd_rsp_data[b]);
      p.poison = poison_of(t.rd_rsp_data_error, t.rd_rsp_data_beat_err, p.data_beats());
      core.tx_transactor.put(p);
    end
  endfunction

  // same rule as the UPLI drivers: beat_err when it is not 0, else error on every beat
  protected function bit [3:0] poison_of(bit error, bit [3:0] beat_err, int unsigned beats);
    bit [3:0] used = (5'd1 << beats) - 1;
    return ((beat_err != 0) ? beat_err : {4{error}}) & used;
  endfunction

endclass: ualink_tl_tx_adapter

// ----------------------------------------------------------------------------
// ualink_tl_rx_adapter : TL -> UPLI
//   req_ap : Requests to be driven by this TL's originator
//   rsp_ap : responses to be driven by this TL's completer
//   A packet keeps its receive buffer until it is out on UPLI. The monitors of the
//   two agents show when that is, and only then its TL credits are released.
//   Not in a TL field, so set here: port ID (port_id), AuthTag 0, UPLI Pool bit
//   (cfg.upli_credit_kind).
// ----------------------------------------------------------------------------
class ualink_tl_rx_adapter extends uvm_component;

  `uvm_component_utils(ualink_tl_rx_adapter)

  uvm_analysis_imp #(ualink_tl_packet, ualink_tl_rx_adapter) pkt_export;
  uvm_analysis_imp_tl_orig_mon #(ualink_upli_orignator_transaction, ualink_tl_rx_adapter) orig_mon_export;
  uvm_analysis_imp_tl_comp_mon #(ualink_upli_completer_transaction, ualink_tl_rx_adapter) comp_mon_export;
  uvm_analysis_port #(ualink_upli_completer_transaction) req_ap;
  uvm_analysis_port #(ualink_upli_orignator_transaction) rsp_ap;

  ualink_tl_core core;
  bit [1:0]      port_id = 0;     // UPLI port of core

  protected ualink_tl_packet req_wait[$], wr_rsp_wait[$], rd_rsp_wait[$];   // not yet out on UPLI
  protected bit toggle;

  function new(string name = "ualink_tl_rx_adapter", uvm_component parent = null);
    super.new(name, parent);
    pkt_export      = new("pkt_export", this);
    orig_mon_export = new("orig_mon_export", this);
    comp_mon_export = new("comp_mon_export", this);
    req_ap          = new("req_ap", this);
    rsp_ap          = new("rsp_ap", this);
  endfunction

  virtual function void reset();
    req_wait.delete();
    wr_rsp_wait.delete();
    rd_rsp_wait.delete();
  endfunction

  virtual task run_phase(uvm_phase phase);
    forever begin
      @(negedge core.vif.upli_resetn);
      reset();
    end
  endtask

  protected function bit upli_pool();
    toggle = !toggle;
    case (core.cfg.upli_credit_kind)
      TL_UPLI_POOL: return 1;
      TL_UPLI_VC:   return 0;
      default:      return toggle;
    endcase
  endfunction

  virtual function void write(ualink_tl_packet p);
    ualink_upli_completer_transaction c;
    ualink_upli_orignator_transaction o;
    bit pool = upli_pool();
    if (!p.is_rsp()) begin
      c = ualink_upli_completer_transaction::type_id::create("rx_req");
      c.req_vld             = 1;
      c.req_port_id         = port_id;
      c.req_cmd             = upli_reqcmd_e'(p.req.cmd);
      c.req_vc              = p.req.vchan;
      c.req_pool            = pool;
      c.req_asi             = p.req.asi;
      c.req_tag             = p.req.tag;
      c.req_attr            = p.req.attr;
      c.req_len             = p.req.len;
      c.req_meta_data       = p.req.metadata;
      c.req_addr            = {p.req.addr, 2'b00};
      c.req_src_phys_acc_id = p.req.srcaccid;
      c.req_dst_phys_acc_id = p.req.dstaccid;
      c.req_num_beats       = p.req.numbeats;
      if (p.data_beats() > 0) begin
        c.orig_data_vld      = 1;
        c.orig_data_port_id  = port_id;
        c.orig_data_vc       = p.req.vchan;
        c.orig_data_pool     = pool;
        c.orig_data          = p.data;
        c.orig_data_byte_en  = p.be;
        c.orig_data_error    = (p.poison != 0);
        c.orig_data_beat_err = p.poison;
      end
      req_wait.push_back(p);
      req_ap.write(c);
      return;
    end
    o = ualink_upli_orignator_transaction::type_id::create("rx_rsp");
    if (!p.rsp.rd_wr) begin
      o.wr_rsp_vld             = 1;
      o.wr_rsp_port_id         = port_id;
      o.wr_rsp_vc              = p.rsp.vchan;
      o.wr_rsp_pool            = pool;
      o.wr_rsp_tag             = p.rsp.tag;
      o.wr_rsp_status          = p.rsp.status;
      o.wr_rsp_src_phys_acc_id = p.rsp.srcaccid;
      o.wr_rsp_dst_phys_acc_id = p.rsp.dstaccid;
      wr_rsp_wait.push_back(p);
    end
    else begin
      o.rd_rsp_vld             = 1;
      o.rd_rsp_port_id         = port_id;
      o.rd_rsp_vc              = p.rsp.vchan;
      o.rd_rsp_pool            = pool;
      o.rd_rsp_tag             = p.rsp.tag;
      o.rd_rsp_status          = p.rsp.status;
      o.rd_rsp_num_beats       = p.rsp.len;
      o.rd_rsp_last            = p.rsp.last;
      o.rd_rsp_src_phys_acc_id = p.rsp.srcaccid;
      o.rd_rsp_dst_phys_acc_id = p.rsp.dstaccid;
      o.rd_rsp_data            = new[p.data.size()];
      foreach (p.data[b]) o.rd_rsp_data[b] = p.data[b];
      o.rd_rsp_data_error      = (p.poison != 0);
      o.rd_rsp_data_beat_err   = p.poison;
      rd_rsp_wait.push_back(p);
    end
    rsp_ap.write(o);
  endfunction

  // Request side: a Request without data is out with ReqVld, one with data with its
  // last OrigData beat. The driver sends one Request at a time per port, in order.
  virtual function void write_tl_orig_mon(ualink_upli_orignator_transaction t);
    if (t.req_vld && t.req_port_id == port_id && !t.req_cmd[5]) out_on_upli(req_wait);
    if (t.orig_data_vld && t.orig_data_port_id == port_id && t.orig_data_last) out_on_upli(req_wait);
  endfunction

  virtual function void write_tl_comp_mon(ualink_upli_completer_transaction t);
    if (t.wr_rsp_vld && t.wr_rsp_port_id == port_id) out_on_upli(wr_rsp_wait);
    if (t.rd_rsp_vld && t.rd_rsp_port_id == port_id && t.rd_rsp_last) out_on_upli(rd_rsp_wait);
  endfunction

  protected function void out_on_upli(ref ualink_tl_packet q[$]);
    if (q.size() == 0) return;      // not from the TL (pass-through mode)
    core.release_packet(q.pop_front());
  endfunction

endclass: ualink_tl_rx_adapter

`endif // UALINK_TL_UPLI_ADAPTER_SV
