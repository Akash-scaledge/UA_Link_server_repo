`ifndef UALINK_DL_CONFIG_SV
`define UALINK_DL_CONFIG_SV

// ----------------------------------------------------------------------------
// Settings of one DL endpoint. Set it in uvm_config_db under the name "cfg" for
// the ualink_dl_env instance. Without one the environment uses the defaults.
// ----------------------------------------------------------------------------
class ualink_dl_config extends uvm_object;

  // Length of one packer tick. 640 ps = 512 bits at 1562.5 MHz (spec 6.4.2.2).
  int unsigned tick_ps           = 640;

  // Depth of the FIFO between the TL adapter and the packer (at least 2)
  int unsigned tl_tx_fifo_depth  = 4;

  // Fill levels of the unbounded TL input FIFO that are reported, once each.
  // No flit is ever dropped.
  int unsigned tl_in_warn_level  = 64;
  int unsigned tl_in_error_level = 1024;

  bit          checker_enable    = 1;
  bit          coverage_enable   = 1;

  `uvm_object_utils_begin(ualink_dl_config)
    `uvm_field_int(tick_ps,           UVM_DEFAULT | UVM_DEC)
    `uvm_field_int(tl_tx_fifo_depth,  UVM_DEFAULT | UVM_DEC)
    `uvm_field_int(tl_in_warn_level,  UVM_DEFAULT | UVM_DEC)
    `uvm_field_int(tl_in_error_level, UVM_DEFAULT | UVM_DEC)
    `uvm_field_int(checker_enable,    UVM_DEFAULT)
    `uvm_field_int(coverage_enable,   UVM_DEFAULT)
  `uvm_object_utils_end

  function new(string name = "ualink_dl_config");
    super.new(name);
  endfunction

  // Returns "" when the settings are usable.
  virtual function string validate();
    if (tick_ps == 0)         return "tick_ps must not be 0";
    if (tl_tx_fifo_depth < 2) return "tl_tx_fifo_depth must be at least 2";
    return "";
  endfunction

endclass: ualink_dl_config

`endif // UALINK_DL_CONFIG_SV
