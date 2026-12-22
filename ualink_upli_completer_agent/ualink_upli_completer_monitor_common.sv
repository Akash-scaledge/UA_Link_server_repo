`ifndef UALINK_UPLI_COMPLETER_MONITOR_COMMON_SV
`define UALINK_UPLI_COMPLETER_MONITOR_COMMON_SV

class ualink_upli_completer_monitor_common #(
  type MONITOR_MP = virtual ualink_upli_completer_interface.upli_comp_mon_mp)
  extends ualink_upli_completer_common#(MONITOR_MP);

  /**
   * CONSTRCTUR: Create a new ualink_upli_completer_active_common class instance.
   *
   * @param cfg ualink_upli_config config class handle
   * @param reporter uvm_report_object class handle
   */
  extern function new (ualink_upli_config cfg, uvm_report_object reporter);

  /**
   * start to start all the process.
   */
  extern virtual task start();

  /**
   * update_on_reset to reset variables of this class when reset asserted.
   */
  extern virtual task update_on_reset();

  /**
   * sample_req_channel_signals to sample write response channel signals.
   */
  extern virtual task sample_wr_rsp_channel_signals();

  /**
   * sample_comp_data_channel_signals to sample read response channel signals.
   */
  extern virtual task sample_rd_rsp_channel_signals();

  /**
   * sample_wr_rsp_credit_signals to sample request channel credit signals.
   */
  extern virtual task sample_req_credit_signals();

  /**
   * sample_comp_data_channel_signals to sample orignator data channel credit signals.
   */
  extern virtual task sample_orig_data_credit_signals();

endclass: ualink_upli_completer_monitor_common

// ==================================================================
function ualink_upli_completer_monitor_common::new(ualink_upli_config cfg, uvm_report_object reporter);
  super.new(cfg, reporter);
  mon_ap_en = 1;   // [upli-trace] this copy publishes on comp_mon_ap
endfunction: new

// ==================================================================
task ualink_upli_completer_monitor_common::start();

  super.start();

  fork
    sample_wr_rsp_channel_signals();
    sample_rd_rsp_channel_signals();
    sample_req_credit_signals();
    sample_orig_data_credit_signals();
  join_none

  wait fork;
endtask: start

// ==================================================================
task ualink_upli_completer_monitor_common::update_on_reset();
  super.update_on_reset();   // [parity] was missing: leaves Drop Mode, clears the credit counters
endtask: update_on_reset

// ==================================================================
// [upli-sb] WrRsp driven by this completer: one item per WrRsp
task ualink_upli_completer_monitor_common::sample_wr_rsp_channel_signals();
  ualink_upli_completer_transaction wr_rsp_h;

  forever begin
    @(`COMP_MON_CB);
    if (`COMP_MON_CB.wr_rsp_vld === 1'b1) begin
      wr_rsp_h = ualink_upli_completer_transaction::type_id::create("wr_rsp_h");
      wr_rsp_h.wr_rsp_vld             = 1;
      wr_rsp_h.wr_rsp_port_id         = `COMP_MON_CB.wr_rsp_port_id;
      wr_rsp_h.wr_rsp_auth_tag        = `COMP_MON_CB.wr_rsp_auth_tag;
      wr_rsp_h.wr_rsp_src_phys_acc_id = `COMP_MON_CB.wr_rsp_src_phys_acc_id;
      wr_rsp_h.wr_rsp_dst_phys_acc_id = `COMP_MON_CB.wr_rsp_dst_phys_acc_id;
      wr_rsp_h.wr_rsp_tag             = `COMP_MON_CB.wr_rsp_tag;
      wr_rsp_h.wr_rsp_status          = `COMP_MON_CB.wr_rsp_status;
      wr_rsp_h.wr_rsp_vc              = `COMP_MON_CB.wr_rsp_vc;
      wr_rsp_h.wr_rsp_pool            = `COMP_MON_CB.wr_rsp_pool;
      wr_rsp_h.wr_rsp_vld_parity      = `COMP_MON_CB.wr_rsp_vld_parity;
      wr_rsp_h.wr_rsp_parity          = `COMP_MON_CB.wr_rsp_parity;
      completer_monitor.comp_mon_ap.write(wr_rsp_h);
    end
  end
endtask: sample_wr_rsp_channel_signals

// ==================================================================
// [upli-sb] RdRsp driven by this completer: one item per data beat
//           (same as the originator monitor: rd_rsp_data[0] = this beat)
task ualink_upli_completer_monitor_common::sample_rd_rsp_channel_signals();
  ualink_upli_completer_transaction rd_rsp_h;

  forever begin
    @(`COMP_MON_CB);
    if (`COMP_MON_CB.rd_rsp_vld === 1'b1) begin
      rd_rsp_h = ualink_upli_completer_transaction::type_id::create("rd_rsp_h");
      rd_rsp_h.rd_rsp_vld             = 1;
      rd_rsp_h.rd_rsp_port_id         = `COMP_MON_CB.rd_rsp_port_id;
      rd_rsp_h.rd_rsp_auth_tag        = `COMP_MON_CB.rd_rsp_auth_tag;
      rd_rsp_h.rd_rsp_src_phys_acc_id = `COMP_MON_CB.rd_rsp_src_phys_acc_id;
      rd_rsp_h.rd_rsp_dst_phys_acc_id = `COMP_MON_CB.rd_rsp_dst_phys_acc_id;
      rd_rsp_h.rd_rsp_tag             = `COMP_MON_CB.rd_rsp_tag;
      rd_rsp_h.rd_rsp_num_beats       = `COMP_MON_CB.rd_rsp_num_beats;
      rd_rsp_h.rd_rsp_status          = `COMP_MON_CB.rd_rsp_status;
      rd_rsp_h.rd_rsp_offset          = `COMP_MON_CB.rd_rsp_offset;
      rd_rsp_h.rd_rsp_last            = `COMP_MON_CB.rd_rsp_last;
      rd_rsp_h.rd_rsp_data_error      = `COMP_MON_CB.rd_rsp_data_error;
      rd_rsp_h.rd_rsp_vc              = `COMP_MON_CB.rd_rsp_vc;
      rd_rsp_h.rd_rsp_pool            = `COMP_MON_CB.rd_rsp_pool;
      rd_rsp_h.rd_rsp_vld_parity      = `COMP_MON_CB.rd_rsp_vld_parity;
      rd_rsp_h.rd_rsp_data_parity     = `COMP_MON_CB.rd_rsp_data_parity;
      rd_rsp_h.rd_rsp_parity          = `COMP_MON_CB.rd_rsp_parity;
      rd_rsp_h.rd_rsp_data            = new[1];
      rd_rsp_h.rd_rsp_data[0]         = `COMP_MON_CB.rd_rsp_data;
      completer_monitor.comp_mon_ap.write(rd_rsp_h);
    end
  end
endtask: sample_rd_rsp_channel_signals

// ==================================================================
// [upli-sb] Request credits released by this completer
task ualink_upli_completer_monitor_common::sample_req_credit_signals();
  ualink_upli_completer_transaction req_credit_h;

  forever begin
    @(`COMP_MON_CB);
    if (`COMP_MON_CB.req_credit_vld > 0) begin
      req_credit_h = ualink_upli_completer_transaction::type_id::create("req_credit_h");
      req_credit_h.req_credit_vld        = `COMP_MON_CB.req_credit_vld;
      req_credit_h.req_credit_pool       = `COMP_MON_CB.req_credit_pool;
      req_credit_h.req_credit_port0_vc   = `COMP_MON_CB.req_credit_port0_vc;
      req_credit_h.req_credit_port1_vc   = `COMP_MON_CB.req_credit_port1_vc;
      req_credit_h.req_credit_port2_vc   = `COMP_MON_CB.req_credit_port2_vc;
      req_credit_h.req_credit_port3_vc   = `COMP_MON_CB.req_credit_port3_vc;
      req_credit_h.req_credit_port0_num  = `COMP_MON_CB.req_credit_port0_num;
      req_credit_h.req_credit_port1_num  = `COMP_MON_CB.req_credit_port1_num;
      req_credit_h.req_credit_port2_num  = `COMP_MON_CB.req_credit_port2_num;
      req_credit_h.req_credit_port3_num  = `COMP_MON_CB.req_credit_port3_num;
      req_credit_h.req_credit_vld_parity = `COMP_MON_CB.req_credit_vld_parity;
      req_credit_h.req_credit_parity     = `COMP_MON_CB.req_credit_parity;
      req_credit_h.req_credit_init_done  = `COMP_MON_CB.req_credit_init_done;
      completer_monitor.comp_mon_ap.write(req_credit_h);
    end
  end
endtask: sample_req_credit_signals

// ==================================================================
// [upli-sb] OrigData credits released by this completer
task ualink_upli_completer_monitor_common::sample_orig_data_credit_signals();
  ualink_upli_completer_transaction orig_data_credit_h;

  forever begin
    @(`COMP_MON_CB);
    if (`COMP_MON_CB.orig_data_credit_vld > 0) begin
      orig_data_credit_h = ualink_upli_completer_transaction::type_id::create("orig_data_credit_h");
      orig_data_credit_h.orig_data_credit_vld        = `COMP_MON_CB.orig_data_credit_vld;
      orig_data_credit_h.orig_data_credit_pool       = `COMP_MON_CB.orig_data_credit_pool;
      orig_data_credit_h.orig_data_credit_port0_vc   = `COMP_MON_CB.orig_data_credit_port0_vc;
      orig_data_credit_h.orig_data_credit_port1_vc   = `COMP_MON_CB.orig_data_credit_port1_vc;
      orig_data_credit_h.orig_data_credit_port2_vc   = `COMP_MON_CB.orig_data_credit_port2_vc;
      orig_data_credit_h.orig_data_credit_port3_vc   = `COMP_MON_CB.orig_data_credit_port3_vc;
      orig_data_credit_h.orig_data_credit_port0_num  = `COMP_MON_CB.orig_data_credit_port0_num;
      orig_data_credit_h.orig_data_credit_port1_num  = `COMP_MON_CB.orig_data_credit_port1_num;
      orig_data_credit_h.orig_data_credit_port2_num  = `COMP_MON_CB.orig_data_credit_port2_num;
      orig_data_credit_h.orig_data_credit_port3_num  = `COMP_MON_CB.orig_data_credit_port3_num;
      orig_data_credit_h.orig_data_credit_vld_parity = `COMP_MON_CB.orig_data_credit_vld_parity;
      orig_data_credit_h.orig_data_credit_parity     = `COMP_MON_CB.orig_data_credit_parity;
      orig_data_credit_h.orig_data_credit_init_done  = `COMP_MON_CB.orig_data_credit_init_done;
      completer_monitor.comp_mon_ap.write(orig_data_credit_h);
    end
  end
endtask: sample_orig_data_credit_signals

`endif // UALINK_UPLI_COMPLETER_MONITOR_COMMON_SV
