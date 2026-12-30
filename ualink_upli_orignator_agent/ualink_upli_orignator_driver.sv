`ifndef UALINK_UPLI_ORIGINATOR_DRIVER_SV
`define UALINK_UPLI_ORIGINATOR_DRIVER_SV

class ualink_upli_originator_driver extends uvm_driver #(ualink_upli_orignator_transaction);

  `uvm_component_utils(ualink_upli_originator_driver)
  `uvm_register_cb(ualink_upli_originator_driver, ualink_upli_callback)

  // Virtual interface handle
  virtual ualink_upli_orignator_interface vif;
  // [p2p] every WrRsp / complete RdRsp (all beats) this originator receives
  uvm_analysis_port #(ualink_upli_orignator_transaction) rsp_out_ap;

  protected ualink_upli_orignator_active_common common;

  extern function new(string name = "ualink_upli_originator_driver", uvm_component parent = null);
  extern virtual function void build_phase(uvm_phase phase);
  extern virtual task run_phase(uvm_phase phase);
  extern virtual function set_common(ualink_upli_orignator_active_common common);

  // [callback] called by the active common; see ualink_upli_callback. Return 0 = drop.
  virtual function bit cb_pre_queue(ualink_upli_transaction xact);
    bit drop;
    `uvm_do_callbacks(ualink_upli_originator_driver, ualink_upli_callback, pre_queue(this, xact, drop))
    return !drop;
  endfunction

  virtual function void cb_pre_drive(ualink_upli_transaction xact);
    `uvm_do_callbacks(ualink_upli_originator_driver, ualink_upli_callback, pre_drive(this, xact))
  endfunction

  virtual function void cb_pre_data_beat(ualink_upli_transaction xact, ualink_upli_data_beat beat);
    `uvm_do_callbacks(ualink_upli_originator_driver, ualink_upli_callback, pre_data_beat(this, xact, beat))
  endfunction

  virtual function void cb_pre_parity(upli_parity_e sig, ref bit invert);
    `uvm_do_callbacks(ualink_upli_originator_driver, ualink_upli_callback, pre_parity(this, sig, invert))
  endfunction

  virtual function void cb_pre_credit(upli_credit_ch_e ch, ualink_upli_credit_beat credit);
    `uvm_do_callbacks(ualink_upli_originator_driver, ualink_upli_callback, pre_credit(this, ch, credit))
  endfunction

  virtual function void cb_post_drive(ualink_upli_transaction xact);
    `uvm_do_callbacks(ualink_upli_originator_driver, ualink_upli_callback, post_drive(this, xact))
  endfunction

  virtual function bit cb_post_receive(ualink_upli_transaction xact);
    bit drop;
    `uvm_do_callbacks(ualink_upli_originator_driver, ualink_upli_callback, post_receive(this, xact, drop))
    return !drop;
  endfunction

endclass: ualink_upli_originator_driver

typedef uvm_callbacks #(ualink_upli_originator_driver, ualink_upli_callback) ualink_upli_orig_drv_cbs;

function ualink_upli_originator_driver::new(string name = "ualink_upli_originator_driver", uvm_component parent = null);
  super.new(name, parent);
endfunction: new

function void ualink_upli_originator_driver::build_phase(uvm_phase phase);
  super.build_phase(phase);
  rsp_out_ap = new("rsp_out_ap", this);   // [p2p]

  if (!uvm_config_db#(virtual ualink_upli_orignator_interface)::get(this, "", "vif", vif)) begin
    `uvm_fatal(get_type_name(), "virtual interface not set for ualink_upli_orignator_driver")
  end
endfunction: build_phase

task ualink_upli_originator_driver::run_phase(uvm_phase phase);
  super.run_phase(phase);
  common.async_init_signals();
  common.update_on_reset();

  forever begin
    @(posedge vif.upli_resetn);

    fork
      common.start();

      begin
        @(negedge vif.upli_resetn);
      end

      forever begin
        seq_item_port.get_next_item(req);
        common.drive_xact(req);
        seq_item_port.item_done();
      end
    join_any

    disable fork;

    common.async_init_signals();
    common.update_on_reset();
  end

endtask: run_phase

function ualink_upli_originator_driver::set_common(ualink_upli_orignator_active_common common);
  this.common = common;
  this.common.driver = this;
endfunction: set_common

`endif // UALINK_UPLI_ORIGINATOR_DRIVER_SV
