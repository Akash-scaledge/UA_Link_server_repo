`ifndef UALINK_SYSTEM_CONFIG_SV
`define UALINK_SYSTEM_CONFIG_SV

// ----------------------------------------------------------------------------
// ualink_system_config : the whole setup. ualink_upli_basic_env builds what it says.
//
//   1. set the fields below
//   2. build()     creates acc_cfg[a].station_cfg[s].port_cfg[p]; a second call starts again
//   3. adjust single devices, stations or ports
//   4. give it to the env: uvm_config_db "sys_cfg". The env calls validate().
//
// The defaults are two accelerators with one x4 port each, connected directly.
// ----------------------------------------------------------------------------
class ualink_system_config extends uvm_object;

  `uvm_object_utils(ualink_system_config)

  ualink_topology_e  topology         = UALINK_DIRECT;
  int unsigned       num_accelerators = 2;               // direct: exactly 2; spec: 1024 at most
  int unsigned       num_stations     = 1;               // per accelerator
  upli_bif_e         bif_mode         = UPLI_BIF_X4_1;   // all stations (spec 2.4)
  ualink_lane_rate_e lane_rate        = UALINK_LANE_200G; // sets the DL flit time
  int unsigned       num_switches     = 0;               // 0 = one per accelerator port (spec 1.1)
  int unsigned       vpod_id[];                          // Virtual Pod of each accelerator, default all 0

  // 1 = the TLs hand over whole UPLI transactions, without FLITs and so without the DL.
  // Only to find out where a failure comes from.
  bit                tl_passthrough   = 0;

  ualink_device_config acc_cfg[];                        // created by build()
  ualink_device_config sw_cfg[];                         // switches, empty until they are implemented

  // What build() used, to notice later changes
  protected bit                m_built;
  protected upli_bif_e         m_bif_mode;
  protected ualink_lane_rate_e m_lane_rate;

  function new(string name = "ualink_system_config");
    super.new(name);
  endfunction

  // Ports per station, 0 for an illegal bif_mode
  virtual function int unsigned num_ports();
    case (bif_mode)
      UPLI_BIF_X4_1: return 1;
      UPLI_BIF_X2_2: return 2;
      UPLI_BIF_X1_4: return 4;
      default:       return 0;
    endcase
  endfunction

  // DL packer tick: 512 bits at the speed of the port, 640 ps for x4 at 200G (spec 6.4.2.2)
  virtual function int unsigned tick_ps();
    return 640 * num_ports() * ((lane_rate == UALINK_LANE_100G) ? 2 : 1);
  endfunction

  // Accelerator at the other end of a direct link
  virtual function int unsigned direct_partner(int unsigned acc);
    return 1 - acc;
  endfunction

  virtual function void build();
    acc_cfg = new[num_accelerators];
    foreach (acc_cfg[a]) begin
      acc_cfg[a]      = ualink_device_config::type_id::create($sformatf("acc_%0d", a));
      acc_cfg[a].kind = UALINK_ACCELERATOR;
      acc_cfg[a].id   = a;
      acc_cfg[a].build(num_stations, bif_mode, num_ports(), tick_ps());
    end
    if (vpod_id.size() == 0) vpod_id = new[num_accelerators];
    m_built     = 1;
    m_bif_mode  = bif_mode;
    m_lane_rate = lane_rate;
  endfunction

  // Uses existing UPLI configs in one station, after build()
  virtual function void set_upli_cfg(int unsigned acc, int unsigned stn, ualink_upli_env_config app,
                                     ualink_upli_env_config tl);
    acc_cfg[acc].station_cfg[stn].set_upli_cfg(app, tl, bif_mode);
  endfunction

  // Plusargs win over the fields. Called by the env.
  //   +TL_PASSTHROUGH=1     see tl_passthrough
  //   +DL_CORRUPT_FLIT=<n>  corrupt_nth of accelerator 0, station 0, port 0 (A to B)
  //   +DL_CORRUPT_RATE=<n>  corrupt_rate of every port
  //   +DL_DELAY=<n>         link_delay of every port
  virtual function void apply_plusargs();
    int unsigned v;
    if ($value$plusargs("TL_PASSTHROUGH=%d", v)) tl_passthrough = (v != 0);
    if ($value$plusargs("DL_CORRUPT_FLIT=%d", v)) acc_cfg[0].station_cfg[0].port_cfg[0].corrupt_nth = v;
    foreach (acc_cfg[a]) foreach (acc_cfg[a].station_cfg[s]) foreach (acc_cfg[a].station_cfg[s].port_cfg[p]) begin
      if ($value$plusargs("DL_CORRUPT_RATE=%d", v)) acc_cfg[a].station_cfg[s].port_cfg[p].corrupt_rate = v;
      if ($value$plusargs("DL_DELAY=%d", v))        acc_cfg[a].station_cfg[s].port_cfg[p].link_delay   = v;
    end
  endfunction

  // Returns "" when the env can build this setup, otherwise what is wrong with it.
  virtual function string validate();
    // Wrong values
    if (num_ports() == 0)        return "bif_mode is not a legal mode";
    if (num_stations == 0)       return "num_stations must be at least 1";
    if (num_accelerators > 1024) return $sformatf("num_accelerators = %0d, the specification allows 1024", num_accelerators);
    if (num_accelerators < 2)    return $sformatf("num_accelerators = %0d, at least 2 are needed", num_accelerators);
    if (topology == UALINK_DIRECT && num_accelerators != 2)
      return $sformatf("num_accelerators = %0d, UALINK_DIRECT needs exactly 2", num_accelerators);
    if (topology == UALINK_DIRECT && num_switches != 0)
      return $sformatf("num_switches = %0d, UALINK_DIRECT has none", num_switches);
    // Right values that the env cannot build yet
    if (topology == UALINK_SWITCHED)  return "topology = UALINK_SWITCHED is not implemented yet";
    if (bif_mode != UPLI_BIF_X4_1)    return $sformatf("bif_mode = %s is not implemented yet", bif_mode.name());
    if (num_stations > 1)             return $sformatf("num_stations = %0d, more than 1 is not implemented yet", num_stations);
    // The configs below
    if (!m_built) return "build() was not called";
    if (acc_cfg.size() != num_accelerators || bif_mode != m_bif_mode || lane_rate != m_lane_rate)
      return "a field was changed after build()";
    if (vpod_id.size() != num_accelerators)
      return $sformatf("vpod_id has %0d entries for %0d accelerators", vpod_id.size(), num_accelerators);
    foreach (acc_cfg[a]) begin
      string problem;
      if (acc_cfg[a] == null) return $sformatf("acc_cfg[%0d] is null", a);
      if (acc_cfg[a].station_cfg.size() != num_stations) return "a field was changed after build()";
      problem = acc_cfg[a].validate();
      if (problem != "") return $sformatf("acc_cfg[%0d].%s", a, problem);
    end
    return "";
  endfunction

  virtual function string convert2string();
    return $sformatf("%s, %0d accelerators, %0d station(s) each, %0d port(s) per station (%s), %s, flit time %0d ps",
                     topology.name(), num_accelerators, num_stations, num_ports(), bif_mode.name(),
                     lane_rate.name(), UALINK_DL_TICKS_PER_FLIT * tick_ps());
  endfunction

endclass: ualink_system_config

`endif // UALINK_SYSTEM_CONFIG_SV
