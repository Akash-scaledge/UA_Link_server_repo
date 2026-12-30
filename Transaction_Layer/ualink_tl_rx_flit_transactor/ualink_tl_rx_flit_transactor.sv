`ifndef UALINK_TL_RX_FLIT_TRANSACTOR_SV
`define UALINK_TL_RX_FLIT_TRANSACTOR_SV

// ----------------------------------------------------------------------------
// ualink_tl_rx_flit_transactor : 64-byte FLITs -> TL packets (spec 5.1.1, 5.1.2, 5.2)
//
//   A half-flit does not say what it is; that follows from "owed", the data
//   half-flits still to come for the control fields already seen:
//
//     owed at start    lower half                upper half
//     0                control                   first data half, or NOP
//     1 (swap rule)    next control              last data half
//     2 or more        data                      data
//
//   A half with its message indicator set is a message. Poisoned Data takes the
//   place of a data half; other messages only delay the sequence.
//   Packets are delivered in the order of their control fields, lowest sector
//   first. Flow Control fields go to the credit manager.
//
//   After an error in the sequence nothing received later can be trusted, so the
//   receiver stops until reset (spec 5.3: it "stops forwarding all received TL Flits").
// ----------------------------------------------------------------------------
class ualink_tl_rx_flit_transactor extends uvm_component;

  `uvm_component_utils(ualink_tl_rx_flit_transactor)
  `uvm_register_cb(ualink_tl_rx_flit_transactor, ualink_tl_callback)

  uvm_analysis_imp  #(ualink_tl_transaction, ualink_tl_rx_flit_transactor) flit_export;
  uvm_analysis_port #(ualink_tl_packet) pkt_ap;

  ualink_tl_config     cfg;     // null in the unit test: no flow control
  ualink_tl_credit_mgr crd;

  protected ualink_tl_packet pend_q[$];    // control field seen, data not complete
  protected tl_half_flit_t   halves[$];    // data halves received for pend_q[0]
  protected bit              is_msg[$];
  protected int unsigned     owed;
  protected bit              stopped;

  // statistics
  int unsigned n_flits, n_req, n_rsp, n_fc_fields, n_msgs, n_lost;

  function new(string name = "ualink_tl_rx_flit_transactor", uvm_component parent = null);
    super.new(name, parent);
    flit_export = new("flit_export", this);
    pkt_ap      = new("pkt_ap", this);
  endfunction

  virtual function void reset();
    pend_q.delete();
    halves.delete();
    is_msg.delete();
    owed    = 0;
    stopped = 0;
  endfunction

  function int unsigned halves_owed();
    return owed;
  endfunction

  function bit is_stopped();
    return stopped;
  endfunction

  virtual function void write(ualink_tl_transaction t);
    ualink_tl_transaction c;
    bit drop;
    if (!$cast(c, t.clone())) `uvm_fatal("TL_RX", "clone failed")   // t may have other readers
    `uvm_do_callbacks(ualink_tl_rx_flit_transactor, ualink_tl_callback, pre_receive_flit(this, c, drop))
    if (!drop) receive_flit(c);
  endfunction

  protected virtual function void receive_flit(ualink_tl_transaction t);
    logic [255:0] lo, up;
    if (stopped) begin
      n_lost++;
      return;
    end
    n_flits++;
    if (t.data_64B.size() != 1) begin
      rx_error($sformatf("FLIT object with %0d data words, expected 1", t.data_64B.size()));
      return;
    end
    lo = t.data_64B[0][255:0];
    up = t.data_64B[0][511:256];

    if (owed >= 2) begin
      data_half(lo, t.msg_ind[0]);
      data_half(up, t.msg_ind[1]);
    end
    else if (owed == 1) begin          // the old packet is finished before new control
      if (t.msg_ind[1] && up[7:0] !== ualink_tl_control_codec::MSG_POISON)
        rx_error($sformatf("message type 0x%02h where the swapped last data half must be", up[7:0]));
      data_half(up, t.msg_ind[1]);
      control_half(lo, t.msg_ind[0]);
      deliver();
    end
    else begin
      control_half(lo, t.msg_ind[0]);
      if (owed > 0) begin
        deliver();                     // packets without data in front of the one with data
        data_half(up, t.msg_ind[1]);
      end
      else if (t.msg_ind[1]) message(up);
      else if (up !== '0)    rx_error($sformatf("upper half must be a NOP half-flit, but is 0x%064h", up));
      deliver();                       // only after the whole FLIT was checked
    end
  endfunction

  protected function void rx_error(string msg);
    if (stopped) return;
    stopped = 1;
    `uvm_error("TL_RX", $sformatf("FLIT %0d: %s; receiver stopped until reset", n_flits, msg))
  endfunction

  protected virtual function void message(logic [255:0] h);
    if (stopped) return;
    n_msgs++;
    case (h[7:0])
      ualink_tl_control_codec::MSG_NOP: ;
      ualink_tl_control_codec::MSG_INIT_DONE:
        if (crd != null) crd.on_init_done(h[8]);
      ualink_tl_control_codec::MSG_POISON:
        rx_error("Poisoned Data message where no data is due");
      default:
        rx_error($sformatf("unknown message type 0x%02h", h[7:0]));
    endcase
  endfunction

  protected virtual function void data_half(logic [255:0] h, bit msg);
    if (stopped) return;
    if (msg && h[7:0] !== ualink_tl_control_codec::MSG_POISON) begin
      message(h);
      return;
    end
    halves.push_back(h);
    is_msg.push_back(msg);
    owed--;
    deliver();
  endfunction

  protected virtual function void control_half(logic [255:0] h, bit msg);
    ualink_tl_packet p, found[$];
    string err;
    bit [`TL_CRD_KINDS-1:0] seen[`TL_CRD_NUM];
    int s;
    if (stopped) return;
    if (msg) begin
      message(h);
      return;
    end
    // The field type is in the top bits of a field, so go down from sector 7.
    s = 7;
    while (s >= 0) begin
      err = "";
      case (h[32*s + 28 +: 4])
        ualink_tl_control_codec::FTYPE_FC: begin
          if (h[32*s +: 32] !== 32'b0) err = flow_control(h[32*s +: 32], seen);
          s -= 1;
        end
        ualink_tl_control_codec::FTYPE_REQ: begin
          if (s != 7 && s != 3) err = "a request must be in sectors 7-4 or 3-0";
          else begin
            p = ualink_tl_packet::type_id::create("req");
            p.kind = TL_PKT_REQ;
            err = ualink_tl_control_codec::decode_req(h[32*(s-3) +: 128], p.req);
            found.push_front(p);
          end
          s -= 4;
        end
        ualink_tl_control_codec::FTYPE_RSP: begin
          if (s % 2 == 0) err = "a response must be in sectors 7-6, 5-4, 3-2 or 1-0";
          else begin
            p = ualink_tl_packet::type_id::create("rsp");
            p.kind = TL_PKT_RSP;
            err = ualink_tl_control_codec::decode_rsp(h[32*(s-1) +: 64], p.rsp);
            found.push_front(p);
          end
          s -= 2;
        end
        ualink_tl_control_codec::FTYPE_COMP_REQ,
        ualink_tl_control_codec::FTYPE_COMP_RSP1,
        ualink_tl_control_codec::FTYPE_COMP_RSP:
          err = "compressed fields are not supported";
        default:
          err = "illegal field type";
      endcase
      if (err != "") begin
        rx_error($sformatf("control half-flit 0x%064h: %s", h, err));
        return;
      end
    end
    foreach (found[i]) begin
      pend_q.push_back(found[i]);
      owed += found[i].num_data_halves();
    end
  endfunction

  // "" or what is wrong. A class may return credits of one kind only once per half-flit.
  protected virtual function string flow_control(tl_fc_field_t f, ref bit [`TL_CRD_KINDS-1:0] seen[`TL_CRD_NUM]);
    int n[`TL_CRD_NUM], k[`TL_CRD_NUM];
    if ($isunknown(f)) return "Flow Control field has X or Z bits";
    n[0] = f.req_cmd[2:0];   k[0] = f.req_cmd[5]  ? int'(f.req_cmd[4:3])  : `TL_CRD_POOL;
    n[1] = f.rsp_cmd[2:0];   k[1] = f.rsp_cmd[5]  ? int'(f.rsp_cmd[4:3])  : `TL_CRD_POOL;
    n[2] = f.req_data[4:0];  k[2] = f.req_data[7] ? int'(f.req_data[6:5]) : `TL_CRD_POOL;
    n[3] = f.rsp_data[4:0];  k[3] = f.rsp_data[7] ? int'(f.rsp_data[6:5]) : `TL_CRD_POOL;
    for (int c = 0; c < `TL_CRD_NUM; c++) if (n[c] != 0) begin
      if (seen[c][k[c]])
        return $sformatf("two Flow Control fields return %s credits of kind %s",
                         ualink_tl_credit_mgr::cls_s(c), ualink_tl_credit_mgr::kind_s(k[c]));
      seen[c][k[c]] = 1;
    end
    n_fc_fields++;
    if (crd != null) crd.on_fc(f);
    return "";
  endfunction

  // passes on every packet at the head of pend_q that has all its data
  protected virtual function void deliver();
    ualink_tl_packet p;
    string err;
    bit drop;
    while (!stopped && pend_q.size() > 0 && halves.size() == pend_q[0].num_data_halves()) begin
      p   = pend_q.pop_front();
      err = ualink_tl_data_codec::join_halves(p, halves, is_msg);
      halves.delete();
      is_msg.delete();
      if (err != "") begin
        rx_error({p.convert2string(), ": ", err});
        return;
      end
      if (p.is_rsp()) n_rsp++;
      else            n_req++;
      `uvm_info("TL_RX", p.convert2string(), UVM_MEDIUM)
      if (crd != null && cfg.fc_enable) crd.on_rx_packet(p);
      drop = 0;
      `uvm_do_callbacks(ualink_tl_rx_flit_transactor, ualink_tl_callback, post_receive_packet(this, p, drop))
      if (!drop) pkt_ap.write(p);
    end
  endfunction

  virtual function void report_phase(uvm_phase phase);
    string lost = "";
    super.report_phase(phase);
    if (crd == null) return;
    if (n_lost > 0) lost = $sformatf("; %0d FLIT(s) ignored after an error", n_lost);
    `uvm_info("TL_RX", $sformatf("received %0d FLIT(s): %0d request(s), %0d response(s), %0d flow control field(s), %0d message(s)%s",
              n_flits, n_req, n_rsp, n_fc_fields, n_msgs, lost), UVM_LOW)
  endfunction

endclass: ualink_tl_rx_flit_transactor

typedef uvm_callbacks #(ualink_tl_rx_flit_transactor, ualink_tl_callback) ualink_tl_rx_cbs;

`endif // UALINK_TL_RX_FLIT_TRANSACTOR_SV
