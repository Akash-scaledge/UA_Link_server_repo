`ifndef UALINK_STATION_CONFIG_SV
`define UALINK_STATION_CONFIG_SV

// ----------------------------------------------------------------------------
// One station: a UPLI interface with an agent pair on each side, and 1, 2 or 4 ports
// ----------------------------------------------------------------------------
class ualink_station_config extends uvm_object;

  `uvm_object_utils(ualink_station_config)

  int unsigned           id = 0;        // number of the station in its device
  ualink_upli_env_config app_cfg;       // agents of the application side
  ualink_upli_env_config tl_upli_cfg;   // agents of the TL side
  ualink_port_config     port_cfg[];

  function new(string name = "ualink_station_config");
    super.new(name);
  endfunction

  virtual function void build(upli_bif_e bif_mode, int unsigned num_ports, int unsigned tick_ps);
    ualink_upli_env_config app = ualink_upli_env_config::type_id::create("app_cfg");
    ualink_upli_env_config tl  = ualink_upli_env_config::type_id::create("tl_upli_cfg");
    set_upli_cfg(app, tl, bif_mode);
    port_cfg = new[num_ports];
    foreach (port_cfg[p]) begin
      port_cfg[p] = ualink_port_config::type_id::create($sformatf("port_%0d", p));
      port_cfg[p].dl_cfg.tick_ps = tick_ps;
    end
  endfunction

  // Uses existing UPLI configs instead of the ones that build() created
  virtual function void set_upli_cfg(ualink_upli_env_config app, ualink_upli_env_config tl, upli_bif_e bif_mode);
    app_cfg     = app;
    tl_upli_cfg = tl;
    foreach (app.orig_cfg[i]) app.orig_cfg[i].bifurgation_mode = bif_mode;
    foreach (app.comp_cfg[i]) app.comp_cfg[i].bifurgation_mode = bif_mode;
    foreach (tl.orig_cfg[i])  tl.orig_cfg[i].bifurgation_mode  = bif_mode;
    foreach (tl.comp_cfg[i])  tl.comp_cfg[i].bifurgation_mode  = bif_mode;
  endfunction

  // The UPLI interface of this station, for both sides
  virtual function void set_vif(virtual ualink_upli_interface vif);
    app_cfg.upli_vif     = vif;
    tl_upli_cfg.upli_vif = vif;
  endfunction

  // Each of the four senders gets the same Pool credits on every port. The application
  // answers the Requests it receives when auto_response = 1.
  virtual function void set_traffic(int unsigned req, int unsigned orig_data, int unsigned wr_rsp,
                                    int unsigned rd_rsp, bit auto_response = 1);
    foreach (app_cfg.orig_cfg[i])     app_cfg.orig_cfg[i].set_pool_credits(req, orig_data, wr_rsp, rd_rsp);
    foreach (app_cfg.comp_cfg[i])     app_cfg.comp_cfg[i].set_pool_credits(req, orig_data, wr_rsp, rd_rsp);
    foreach (tl_upli_cfg.orig_cfg[i]) tl_upli_cfg.orig_cfg[i].set_pool_credits(req, orig_data, wr_rsp, rd_rsp);
    foreach (tl_upli_cfg.comp_cfg[i]) tl_upli_cfg.comp_cfg[i].set_pool_credits(req, orig_data, wr_rsp, rd_rsp);
    foreach (app_cfg.comp_cfg[i])     app_cfg.comp_cfg[i].auto_response = auto_response;
  endfunction

  // Returns "" when the settings are usable.
  virtual function string validate();
    if (app_cfg == null || tl_upli_cfg == null) return "app_cfg or tl_upli_cfg is null";
    if (app_cfg.orig_cfg.size() == 0 || app_cfg.comp_cfg.size() == 0)
      return "app_cfg needs an originator and a completer";
    if (tl_upli_cfg.orig_cfg.size() == 0 || tl_upli_cfg.comp_cfg.size() == 0)
      return "tl_upli_cfg needs an originator and a completer";
    foreach (port_cfg[p]) begin
      string problem;
      if (port_cfg[p] == null) return $sformatf("port_cfg[%0d] is null", p);
      problem = port_cfg[p].validate();
      if (problem != "") return $sformatf("port_cfg[%0d]: %s", p, problem);
    end
    return "";
  endfunction

endclass: ualink_station_config

`endif // UALINK_STATION_CONFIG_SV
