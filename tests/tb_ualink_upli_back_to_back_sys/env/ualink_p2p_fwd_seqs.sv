`ifndef UALINK_P2P_FWD_SEQS_SV
`define UALINK_P2P_FWD_SEQS_SV

// ----------------------------------------------------------------------------
// TL <-> TL pass-through (stand-in for TL TX flits -> link -> TL RX).
// ualink_p2p_fwd_req_seq : runs on a TL originator; sends every Request its
//                          peer TL's completer received.
// ualink_p2p_fwd_rsp_seq : runs on a TL completer; sends every Response its
//                          peer TL's originator received.
// ----------------------------------------------------------------------------
class ualink_p2p_fwd_req_seq extends uvm_sequence #(ualink_upli_orignator_transaction);
  `uvm_object_utils(ualink_p2p_fwd_req_seq)

  uvm_tlm_analysis_fifo #(ualink_upli_completer_transaction) fifo;

  function new(string name = "ualink_p2p_fwd_req_seq");
    super.new(name);
  endfunction

  virtual task body();
    ualink_upli_completer_transaction c;
    forever begin
      fifo.get(c);
      req = ualink_upli_orignator_transaction::type_id::create("fwd_req");
      req.req_vld             = 1;
      req.req_port_id         = c.req_port_id;
      req.req_asi             = c.req_asi;
      req.req_auth_tag        = c.req_auth_tag;
      req.req_src_phys_acc_id = c.req_src_phys_acc_id;
      req.req_dst_phys_acc_id = c.req_dst_phys_acc_id;
      req.req_tag             = c.req_tag;
      req.req_num_beats       = c.req_num_beats;
      req.req_addr            = c.req_addr;
      req.req_cmd             = c.req_cmd;
      req.req_len             = c.req_len;
      req.req_attr            = c.req_attr;
      req.req_meta_data       = c.req_meta_data;
      req.req_vc              = c.req_vc;
      req.req_pool            = c.req_pool;
      req.orig_data_vld       = c.orig_data_vld;
      req.orig_data_port_id   = c.orig_data_port_id;
      req.orig_data_vc        = c.orig_data_vc;
      req.orig_data_pool      = c.orig_data_pool;
      req.orig_data_error     = c.orig_data_error;
      req.orig_data_beat_err  = c.orig_data_beat_err;   // [parity] poison stays on its beat
      req.orig_data           = c.orig_data;
      req.orig_data_byte_en   = c.orig_data_byte_en;
      `uvm_info("TL_P2P", $sformatf("%s forwards Req Cmd=0x%0h Tag=0x%0h (%0d data beat(s)) to the peer accelerator",
                get_sequencer().get_full_name(), req.req_cmd, req.req_tag, req.orig_data.size()), UVM_LOW)
      start_item(req);
      finish_item(req);
    end
  endtask
endclass: ualink_p2p_fwd_req_seq

class ualink_p2p_fwd_rsp_seq extends uvm_sequence #(ualink_upli_completer_transaction);
  `uvm_object_utils(ualink_p2p_fwd_rsp_seq)

  uvm_tlm_analysis_fifo #(ualink_upli_orignator_transaction) fifo;

  function new(string name = "ualink_p2p_fwd_rsp_seq");
    super.new(name);
  endfunction

  virtual task body();
    ualink_upli_orignator_transaction o;
    forever begin
      fifo.get(o);
      req = ualink_upli_completer_transaction::type_id::create("fwd_rsp");
      if (o.wr_rsp_vld) begin
        req.wr_rsp_vld             = 1;
        req.wr_rsp_port_id         = o.wr_rsp_port_id;
        req.wr_rsp_auth_tag        = o.wr_rsp_auth_tag;
        req.wr_rsp_src_phys_acc_id = o.wr_rsp_src_phys_acc_id;
        req.wr_rsp_dst_phys_acc_id = o.wr_rsp_dst_phys_acc_id;
        req.wr_rsp_tag             = o.wr_rsp_tag;
        req.wr_rsp_status          = o.wr_rsp_status;
        req.wr_rsp_vc              = o.wr_rsp_vc;
        req.wr_rsp_pool            = o.wr_rsp_pool;
      end
      if (o.rd_rsp_vld) begin
        req.rd_rsp_vld             = 1;
        req.rd_rsp_port_id         = o.rd_rsp_port_id;
        req.rd_rsp_auth_tag        = o.rd_rsp_auth_tag;
        req.rd_rsp_src_phys_acc_id = o.rd_rsp_src_phys_acc_id;
        req.rd_rsp_dst_phys_acc_id = o.rd_rsp_dst_phys_acc_id;
        req.rd_rsp_tag             = o.rd_rsp_tag;
        req.rd_rsp_num_beats       = o.rd_rsp_num_beats;
        req.rd_rsp_status          = o.rd_rsp_status;
        req.rd_rsp_data_error      = o.rd_rsp_data_error;
        req.rd_rsp_data_beat_err   = o.rd_rsp_data_beat_err;   // [parity]
        req.rd_rsp_vc              = o.rd_rsp_vc;
        req.rd_rsp_pool            = o.rd_rsp_pool;
        req.rd_rsp_data            = o.rd_rsp_data;
      end
      `uvm_info("TL_P2P", $sformatf("%s forwards %s Tag=0x%0h back to the requesting accelerator",
                get_sequencer().get_full_name(), o.rd_rsp_vld ? "RdRsp" : "WrRsp",
                o.rd_rsp_vld ? o.rd_rsp_tag : o.wr_rsp_tag), UVM_LOW)
      start_item(req);
      finish_item(req);
    end
  endtask
endclass: ualink_p2p_fwd_rsp_seq

`endif // UALINK_P2P_FWD_SEQS_SV
