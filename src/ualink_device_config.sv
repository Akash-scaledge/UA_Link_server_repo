`ifndef UALINK_DEVICE_CONFIG_SV
`define UALINK_DEVICE_CONFIG_SV

// ----------------------------------------------------------------------------
// One accelerator or one switch
// ----------------------------------------------------------------------------
class ualink_device_config extends uvm_object;

  `uvm_object_utils(ualink_device_config)

  ualink_device_kind_e  kind = UALINK_ACCELERATOR;
  int unsigned          id   = 0;         // index in ualink_system_config.acc_cfg / sw_cfg
  bit [9:0]             acc_id = 0;       // accelerator ID in the Requests, from ualink_system_config.acc_id
  ualink_impl_e         impl = UALINK_VIP;
  ualink_station_config station_cfg[];

  function new(string name = "ualink_device_config");
    super.new(name);
  endfunction

  // Short name in messages and in the logs: the accelerator ID in hex. The default IDs
  // 0x00A and 0x00B give A and B.
  virtual function string label();
    string s;
    if (kind == UALINK_SWITCH) return $sformatf("SW%0d", id);
    s = $sformatf("%0h", acc_id);
    return s.toupper();
  endfunction

  // Name in file names, always the same length: acc00A
  virtual function string file_label();
    string s;
    if (kind == UALINK_SWITCH) return $sformatf("sw%0d", id);
    s = $sformatf("%03h", acc_id);
    return {"acc", s.toupper()};
  endfunction

  virtual function void build(int unsigned num_stations, upli_bif_e bif_mode, int unsigned num_ports,
                              int unsigned tick_ps);
    station_cfg = new[num_stations];
    foreach (station_cfg[s]) begin
      station_cfg[s] = ualink_station_config::type_id::create($sformatf("stn_%0d", s));
      station_cfg[s].id = s;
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
