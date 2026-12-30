`ifndef UALINK_SYS_CONFIG_TEST_SV
`define UALINK_SYS_CONFIG_TEST_SV

// ----------------------------------------------------------------------------
// [sys-cfg] ualink_sys_config_test
//   1. ualink_system_config: the default setup is accepted, and every wrong or not yet
//      implemented value is rejected with a message that names it.
//   2. The env follows the config: random traffic A -> B with 100G lanes, one station of
//      2 ports, other accelerator IDs, a longer link and CRC errors from B to A only. The
//      scoreboard checks the data and the IDs.
// ----------------------------------------------------------------------------
class ualink_sys_config_test extends upli_sb_rand_test;

  `uvm_component_utils(ualink_sys_config_test)

  function new(string name = "ualink_sys_config_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void configure_system();
    super.configure_system();
    m_sys_cfg.lane_rate    = UALINK_LANE_100G;
    m_sys_cfg.num_stations = 1;
    m_sys_cfg.bif_mode     = UPLI_BIF_X2_2;
    m_sys_cfg.acc_id       = '{10'h010, 10'h3FF};
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    m_sys_cfg.acc_cfg[0].station_cfg[0].port_cfg[0].link_delay   = 7;
    m_sys_cfg.acc_cfg[1].station_cfg[0].port_cfg[0].corrupt_rate = 50;
    check_values();
  endfunction

  function void expect_problem(ualink_system_config c, string word, string what);
    string problem = c.validate();
    if (word == "" && problem != "")
      `uvm_error("SYS_CFG_TEST", $sformatf("%s was rejected: %s", what, problem))
    if (word != "" && (problem == "" || !has_word(problem, word)))
      `uvm_error("SYS_CFG_TEST", $sformatf("%s: expected a message with \"%s\", got \"%s\"", what, word, problem))
  endfunction

  function bit has_word(string text, string word);
    for (int i = 0; i + word.len() <= text.len(); i++)
      if (text.substr(i, i + word.len() - 1) == word) return 1;
    return 0;
  endfunction

  function void check_tick(upli_bif_e mode, ualink_lane_rate_e rate, int unsigned ports, int unsigned tick);
    ualink_system_config c = ualink_system_config::type_id::create("c");
    c.bif_mode  = mode;
    c.lane_rate = rate;
    c.build();
    if (c.acc_cfg[1].station_cfg[0].port_cfg.size() != ports)
      `uvm_error("SYS_CFG_TEST", $sformatf("%s: %0d ports, expected %0d", mode.name(), c.acc_cfg[1].station_cfg[0].port_cfg.size(), ports))
    foreach (c.acc_cfg[1].station_cfg[0].port_cfg[p])
      if (c.acc_cfg[1].station_cfg[0].port_cfg[p].dl_cfg.tick_ps != tick)
        `uvm_error("SYS_CFG_TEST", $sformatf("%s %s: tick_ps %0d, expected %0d", mode.name(), rate.name(),
                                             c.acc_cfg[1].station_cfg[0].port_cfg[p].dl_cfg.tick_ps, tick))
  endfunction

  function void check_values();
    ualink_system_config c;
    c = ualink_system_config::type_id::create("c");
    expect_problem(c, "build()", "config without build()");
    c.build();
    expect_problem(c, "", "default config");
    c.lane_rate = UALINK_LANE_100G;
    expect_problem(c, "after build()", "lane_rate changed after build()");

    c = ualink_system_config::type_id::create("c");  c.num_accelerators = 3;  c.build();
    expect_problem(c, "exactly 2", "3 accelerators, direct");
    c = ualink_system_config::type_id::create("c");  c.num_accelerators = 1;  c.build();
    expect_problem(c, "at least 2", "1 accelerator");
    c = ualink_system_config::type_id::create("c");  c.num_accelerators = 1025;
    expect_problem(c, "1024", "1025 accelerators");
    c = ualink_system_config::type_id::create("c");  c.num_switches = 1;  c.build();
    expect_problem(c, "num_switches", "a switch in a direct setup");
    c = ualink_system_config::type_id::create("c");  c.num_stations = 0;  c.build();
    expect_problem(c, "num_stations", "0 stations");
    c = ualink_system_config::type_id::create("c");  c.vpod_id = new[3];  c.build();
    expect_problem(c, "vpod_id", "3 Virtual Pod IDs for 2 accelerators");

    c = ualink_system_config::type_id::create("c");  c.acc_id = '{10'h005, 10'h005};  c.build();
    expect_problem(c, "acc_id[0] and acc_id[1] are both 0x005", "the same ID twice");
    c = ualink_system_config::type_id::create("c");  c.acc_id = '{10'h005};  c.build();
    expect_problem(c, "acc_id has 1 entries", "one ID for 2 accelerators");
    c = ualink_system_config::type_id::create("c");  c.num_stations = 2;  c.bif_mode = UPLI_BIF_X1_4;  c.build();
    expect_problem(c, "", "2 stations of 4 ports");

    // Legal, but the env cannot build them yet
    c = ualink_system_config::type_id::create("c");  c.topology = UALINK_SWITCHED;  c.num_accelerators = 4;  c.build();
    expect_problem(c, "UALINK_SWITCHED is not implemented yet", "switched setup");
    c = ualink_system_config::type_id::create("c");  c.build();  c.acc_cfg[1].impl = UALINK_RTL_CORE;
    expect_problem(c, "acc_cfg[1].impl = UALINK_RTL_CORE is not implemented yet", "RTL as accelerator 1");

    // Values of one port
    c = ualink_system_config::type_id::create("c");  c.build();
    c.acc_cfg[0].station_cfg[0].port_cfg[0].corrupt_rate = 1001;
    expect_problem(c, "acc_cfg[0].station_cfg[0].port_cfg[0]: corrupt_rate", "corrupt_rate 1001");
    c = ualink_system_config::type_id::create("c");  c.build();
    c.acc_cfg[1].station_cfg[0].port_cfg[0].dl_cfg.llr_enable = 0;
    expect_problem(c, "llr_enable", "DL without replay");

    // Ports and DL tick, spec 6.4.2.2
    check_tick(UPLI_BIF_X4_1, UALINK_LANE_200G, 1, 640);
    check_tick(UPLI_BIF_X2_2, UALINK_LANE_200G, 2, 1280);
    check_tick(UPLI_BIF_X1_4, UALINK_LANE_200G, 4, 2560);
    check_tick(UPLI_BIF_X4_1, UALINK_LANE_100G, 1, 1280);
    check_tick(UPLI_BIF_X2_2, UALINK_LANE_100G, 2, 2560);
    check_tick(UPLI_BIF_X1_4, UALINK_LANE_100G, 4, 5120);
    `uvm_info("SYS_CFG_TEST", "config values checked", UVM_LOW)
  endfunction

  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (m_env.dl_a.cfg.tick_ps != 2560 || m_env.dl_b.cfg.tick_ps != 2560)
      `uvm_error("SYS_CFG_TEST", "the DLs do not run at 100G per lane")
    if (m_env.tl_env.tl_cfg   != m_sys_cfg.acc_cfg[0].station_cfg[0].port_cfg[0].tl_cfg ||
        m_env.tl_env_b.tl_cfg != m_sys_cfg.acc_cfg[1].station_cfg[0].port_cfg[0].tl_cfg)
      `uvm_error("SYS_CFG_TEST", "a TL does not use the tl_cfg of its port")
    if ($test$plusargs("DL_")) return;          // they change what is checked below
    if (m_env.pl_a2b.delay_slots != 7 || m_env.pl_b2a.delay_slots != 2)
      `uvm_error("SYS_CFG_TEST", "link_delay did not reach the links")
    if (m_env.pl_a2b.n_corrupted != 0 || m_env.pl_b2a.n_corrupted == 0)
      `uvm_error("SYS_CFG_TEST", $sformatf("CRC errors: %0d A to B, %0d B to A; expected them from B to A only",
                                           m_env.pl_a2b.n_corrupted, m_env.pl_b2a.n_corrupted))
  endfunction

endclass: ualink_sys_config_test

`endif // UALINK_SYS_CONFIG_TEST_SV
