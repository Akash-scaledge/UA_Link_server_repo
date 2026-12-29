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

  // Release 2: link level replay and DL link states (spec 6.6, 6.7.1). With 0 the
  // endpoint works exactly as in Release 1. Both ends of a link need the same value.
  bit          llr_enable        = 0;

  // Enable the link once after start-up and after reinit(). With 0 the higher layer
  // has to call ualink_dl_env.enable().
  bit          auto_enable       = 1;

  // Codewords per FEC interleave group: 1, 2 or 4. Only used by the default
  // ualink_dl_slot_info.
  int unsigned cw_interleave     = 4;

  // Entries of the Tx replay buffer, 1 to 255 (spec 6.6.6.5). Full rate needs about
  // one round trip in flit times.
  int unsigned replay_depth      = 64;

  // Rx replay buffer: fill level that is reported as an error, and flit times until a
  // flit is consumed (for tests, normally 0)
  int unsigned rx_buffer_level   = 64;
  int unsigned rx_consume_delay  = 0;

  bit          checker_enable    = 1;
  bit          coverage_enable   = 1;

  `uvm_object_utils_begin(ualink_dl_config)
    `uvm_field_int(tick_ps,           UVM_DEFAULT | UVM_DEC)
    `uvm_field_int(tl_tx_fifo_depth,  UVM_DEFAULT | UVM_DEC)
    `uvm_field_int(tl_in_warn_level,  UVM_DEFAULT | UVM_DEC)
    `uvm_field_int(tl_in_error_level, UVM_DEFAULT | UVM_DEC)
    `uvm_field_int(llr_enable,        UVM_DEFAULT)
    `uvm_field_int(auto_enable,       UVM_DEFAULT)
    `uvm_field_int(cw_interleave,     UVM_DEFAULT | UVM_DEC)
    `uvm_field_int(replay_depth,      UVM_DEFAULT | UVM_DEC)
    `uvm_field_int(rx_buffer_level,   UVM_DEFAULT | UVM_DEC)
    `uvm_field_int(rx_consume_delay,  UVM_DEFAULT | UVM_DEC)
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
    if (!(cw_interleave inside {1, 2, 4})) return "cw_interleave must be 1, 2 or 4";
    if (!(replay_depth inside {[1:255]}))  return "replay_depth must be 1 to 255";
    return "";
  endfunction

endclass: ualink_dl_config

`endif // UALINK_DL_CONFIG_SV
