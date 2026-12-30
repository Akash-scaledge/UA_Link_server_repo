`ifndef UALINK_DEVICE_CONFIG_SV
`define UALINK_DEVICE_CONFIG_SV

// ----------------------------------------------------------------------------
// One accelerator or one switch
// ----------------------------------------------------------------------------
class ualink_device_config extends uvm_object;

  `uvm_object_utils(ualink_device_config)

  ualink_device_kind_e  kind = UALINK_ACCELERATOR;
  int unsigned          id   = 0;
  ualink_impl_e         impl = UALINK_VIP;
  ualink_station_config station_cfg[];

  function new(string name = "ualink_device_config");
    super.new(name);
  endfunction

  // Name in log files and messages: A, B, .. Z, then ACC26, ACC27, ..
  virtual function string label();
    if (kind == UALINK_SWITCH) return $sformatf("SW%0d", id);
    if (id < 26)               return $sformatf("%c", 8'("A" + id));
    return $sformatf("ACC%0d", id);
  endfunction

  virtual function void build(int unsigned num_stations, upli_bif_e bif_mode, int unsigned num_ports,
                              int unsigned tick_ps);
    station_cfg = new[num_stations];
    foreach (station_cfg[s]) begin
      station_cfg[s] = ualink_station_config::type_id::create($sformatf("stn_%0d", s));
      station_cfg[s].build(bif_mode, num_ports, tick_ps);
    end
  endfunction

  // Returns "" when the settings are usable.
  virtual function string validate();
    if (impl != UALINK_VIP) return $sformatf("impl = %s is not implemented yet", impl.name());
    foreach (station_cfg[s]) begin
      string problem;
      if (station_cfg[s] == null) return $sformatf("station_cfg[%0d] is null", s);
      problem = station_cfg[s].validate();
      if (problem != "") return $sformatf("station_cfg[%0d].%s", s, problem);
    end
    return "";
  endfunction

endclass: ualink_device_config

`endif // UALINK_DEVICE_CONFIG_SV
