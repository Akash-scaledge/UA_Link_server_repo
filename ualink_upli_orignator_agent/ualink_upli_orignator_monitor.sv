`ifndef UALINK_UPLI_ORIGINATOR_MONITOR_SV
`define UALINK_UPLI_ORIGINATOR_MONITOR_SV

class ualink_upli_originator_monitor extends uvm_monitor;

  `uvm_component_utils(ualink_upli_originator_monitor)
  `uvm_register_cb(ualink_upli_originator_monitor, ualink_upli_callback)

  // Virtual interface
  virtual ualink_upli_orignator_interface vif;

  // Analysis Port
  uvm_analysis_port#(ualink_upli_orignator_transaction) orig_mon_ap;

  ualink_upli_orignator_monitor_common common;

  extern function new(string name = "ualink_upli_originator_monitor", uvm_component parent = null);
  extern virtual function void build_phase(uvm_phase phase);
  extern virtual task run_phase(uvm_phase phase);
  extern virtual function set_common(ualink_upli_orignator_monitor_common common);

  // [callback] every item goes to the analysis port through this function
  virtual function void publish(ualink_upli_orignator_transaction t);
    `uvm_do_callbacks(ualink_upli_originator_monitor, ualink_upli_callback, post_monitor(this, t))
    orig_mon_ap.write(t);
  endfunction

endclass: ualink_upli_originator_monitor

typedef uvm_callbacks #(ualink_upli_originator_monitor, ualink_upli_callback) ualink_upli_orig_mon_cbs;

function ualink_upli_originator_monitor::new(string name = "ualink_upli_originator_monitor", uvm_component parent = null);
  super.new(name, parent);
  orig_mon_ap = new("orig_mon_ap", this);
endfunction

function void ualink_upli_originator_monitor::build_phase(uvm_phase phase);
  super.build_phase(phase);

  if (!uvm_config_db#(virtual ualink_upli_orignator_interface)::get(this, "", "vif", vif)) begin
    `uvm_fatal(get_type_name(), "virtual interface not set for ualink_upli_originator_monitor")
  end
endfunction: build_phase

task ualink_upli_originator_monitor::run_phase(uvm_phase phase);
  super.run_phase(phase);
  common.update_on_reset();
  forever begin
    @(posedge vif.upli_resetn);

    fork
      common.start();
      begin
        @(negedge vif.upli_resetn);
      end
    join_any

    disable fork;
    common.update_on_reset();
  end
endtask: run_phase

function ualink_upli_originator_monitor::set_common(ualink_upli_orignator_monitor_common common);
  this.common = common;
endfunction: set_common

`endif // UALINK_UPLI_ORIGINATOR_MONITOR_SV
