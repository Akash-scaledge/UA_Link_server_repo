
`ifndef UALINK_UPLI_BASE_TEST_SV
`define UALINK_UPLI_BASE_TEST_SV

class ualink_upli_base_test extends uvm_test;
  `uvm_component_utils(ualink_upli_base_test)

  // ------------------------------------------------------------
  // Handles
  // ------------------------------------------------------------
  ualink_upli_basic_env      m_env;
  ualink_upli_cust_config    m_cfg;
  // [p2p] Accelerator B app config, and separate configs for the TL agents
  ualink_upli_cust_config    m_cfg_b;      // upli_env_b (Accelerator B application side)
  ualink_upli_cust_config    m_tl_cfg;     // tl_env    (TL-A: tl_rx_agent comp_cfg[0], tl_tx_agent orig_cfg[0])
  ualink_upli_cust_config    m_tl_cfg_b;   // tl_env_b  (TL-B)
  // [sys-cfg] the whole setup. The four configs above are the ones of station 0 of
  //           accelerators 0 (A) and 1 (B). Change it in configure_system().
  ualink_system_config       m_sys_cfg;

  // ------------------------------------------------------------
  // Extern Method Declarations
  // ------------------------------------------------------------
  extern function new(string name = "ualink_upli_base_test",
                      uvm_component parent = null);

  extern function void build_phase(uvm_phase phase);

  // [sys-cfg] A test sets the fields of m_sys_cfg here, before build() creates the
  //           device, station and port configs. Single ports can be changed in
  //           build_phase after super.build_phase().
  //           Here: 2 stations of 4 ports each, so 8 ports per accelerator.
  extern virtual function void configure_system();

  // [sys-cfg] +NUM_STATIONS=<n> and +NUM_PORTS=<1|2|4 per station> win over configure_system()
  extern virtual function void apply_topology_plusargs();

  // [sys-cfg] interfaces of stations 1 and up
  extern virtual function void connect_other_stations();

  extern function void end_of_elaboration_phase(uvm_phase phase);

endclass : ualink_upli_base_test

// ============================================================
// Function Definitions (Outside Class)
// ============================================================

function ualink_upli_base_test::new(string name = "ualink_upli_base_test",
                                    uvm_component parent = null);
  super.new(name, parent);
endfunction : new

// ------------------------------------------------------------
// build_phase
// ------------------------------------------------------------
function void ualink_upli_base_test::build_phase(uvm_phase phase);
  super.build_phase(phase);

  // Create CUSTOM config object
  m_cfg = ualink_upli_cust_config::type_id::create("m_cfg");

  // Create environment
  m_env = ualink_upli_basic_env::type_id::create("m_env", this);

  // Get UPLI virtual interface from config DB
  if (!uvm_config_db#(virtual ualink_upli_interface)::get(
        this, "", "upli_vif", m_cfg.upli_vif)) begin
    `uvm_fatal(
      $sformatf("%0s | build_phase", get_full_name()),
      "upli_intf not found in uvm_config_db"
    )
  end
  
  // [p2p] Accelerator B + separate TL configs
  m_cfg_b    = ualink_upli_cust_config::type_id::create("m_cfg_b");
  m_tl_cfg   = ualink_upli_cust_config::type_id::create("m_tl_cfg");
  m_tl_cfg_b = ualink_upli_cust_config::type_id::create("m_tl_cfg_b");
  if (!uvm_config_db#(virtual ualink_upli_interface)::get(this, "", "upli_vif_b", m_cfg_b.upli_vif))
    `uvm_fatal(get_full_name(), "upli_vif_b (Accelerator B interface) not found in uvm_config_db")
  m_tl_cfg.upli_vif   = m_cfg.upli_vif;
  m_tl_cfg_b.upli_vif = m_cfg_b.upli_vif;

  // [sys-cfg] the setup, with the four configs above in station 0 of A and B
  m_sys_cfg = ualink_system_config::type_id::create("m_sys_cfg");
  configure_system();
  apply_topology_plusargs();
  m_sys_cfg.build();
  m_sys_cfg.set_upli_cfg(0, 0, m_cfg,   m_tl_cfg);
  m_sys_cfg.set_upli_cfg(1, 0, m_cfg_b, m_tl_cfg_b);
  connect_other_stations();
  uvm_config_db#(ualink_system_config)::set(this, "m_env", "sys_cfg", m_sys_cfg);

endfunction : build_phase

function void ualink_upli_base_test::configure_system();
  m_sys_cfg.num_stations = 2;
  m_sys_cfg.bif_mode     = UPLI_BIF_X1_4;
endfunction : configure_system

function void ualink_upli_base_test::apply_topology_plusargs();
  int unsigned n;
  void'($value$plusargs("NUM_STATIONS=%d", m_sys_cfg.num_stations));
  if ($value$plusargs("NUM_PORTS=%d", n))
    case (n)
      1:       m_sys_cfg.bif_mode = UPLI_BIF_X4_1;
      2:       m_sys_cfg.bif_mode = UPLI_BIF_X2_2;
      4:       m_sys_cfg.bif_mode = UPLI_BIF_X1_4;
      default: `uvm_fatal("SYS_CFG", $sformatf("+NUM_PORTS=%0d: a station has 1, 2 or 4 ports", n))
    endcase
endfunction : apply_topology_plusargs

function void ualink_upli_base_test::connect_other_stations();
  virtual ualink_upli_interface vif;
  if (m_sys_cfg.num_stations > `UALINK_MAX_STN)
    `uvm_fatal("SYS_CFG", $sformatf("num_stations = %0d, but the bench was compiled for %0d: add +define+UALINK_MAX_STN=%0d",
                                    m_sys_cfg.num_stations, `UALINK_MAX_STN, m_sys_cfg.num_stations))
  for (int s = 1; s < m_sys_cfg.num_stations; s++) begin
    if (!uvm_config_db#(virtual ualink_upli_interface)::get(this, "", $sformatf("upli_vif_s%0d", s), vif))
      `uvm_fatal("SYS_CFG", $sformatf("upli_vif_s%0d not found in uvm_config_db", s))
    m_sys_cfg.acc_cfg[0].station_cfg[s].set_vif(vif);
    if (!uvm_config_db#(virtual ualink_upli_interface)::get(this, "", $sformatf("upli_vif_b_s%0d", s), vif))
      `uvm_fatal("SYS_CFG", $sformatf("upli_vif_b_s%0d not found in uvm_config_db", s))
    m_sys_cfg.acc_cfg[1].station_cfg[s].set_vif(vif);
  end
endfunction : connect_other_stations

// ------------------------------------------------------------
// end_of_elaboration_phase
// ------------------------------------------------------------
function void ualink_upli_base_test::end_of_elaboration_phase(uvm_phase phase);
  super.end_of_elaboration_phase(phase);

  `uvm_info(get_full_name(),
            "UALINK UPLI base test elaboration complete",
            UVM_LOW)
  uvm_top.print_topology();
endfunction : end_of_elaboration_phase

`endif // UALINK_UPLI_BASE_TEST_SV
