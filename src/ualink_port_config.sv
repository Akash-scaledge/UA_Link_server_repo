`ifndef UALINK_PORT_CONFIG_SV
`define UALINK_PORT_CONFIG_SV

// ----------------------------------------------------------------------------
// One port of a station: its TL, its DL, and the link it sends on
// ----------------------------------------------------------------------------
class ualink_port_config extends uvm_object;

  `uvm_object_utils(ualink_port_config)

  ualink_tl_config tl_cfg;
  ualink_dl_config dl_cfg;            // tick_ps is set by ualink_system_config.build()

  // The link from this port to its partner
  int unsigned link_delay   = 2;      // flit times
  int unsigned corrupt_rate = 0;      // CRC errors in n of 1000 DL Flits
  int unsigned corrupt_nth  = 0;      // a CRC error in payload DL Flit n, 0 = none

  function new(string name = "ualink_port_config");
    super.new(name);
    tl_cfg            = ualink_tl_config::type_id::create("tl_cfg");
    dl_cfg            = ualink_dl_config::type_id::create("dl_cfg");
    dl_cfg.llr_enable = 1;            // the DL always runs with link level replay
  endfunction

  // Returns "" when the settings are usable.
  virtual function string validate();
    if (tl_cfg == null)      return "tl_cfg is null";
    if (dl_cfg == null)      return "dl_cfg is null";
    if (!dl_cfg.llr_enable)  return "dl_cfg.llr_enable must be 1";
    if (corrupt_rate > 1000) return "corrupt_rate must be 0 to 1000";
    return dl_cfg.validate();
  endfunction

endclass: ualink_port_config

`endif // UALINK_PORT_CONFIG_SV
