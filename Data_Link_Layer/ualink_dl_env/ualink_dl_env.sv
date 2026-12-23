`ifndef UALINK_DL_ENV_SV
`define UALINK_DL_ENV_SV

// ----------------------------------------------------------------------------
// ualink_dl_env : one reusable Data Link endpoint, Release 1
//
//   tl_tx_export  <- the TL's flit_ap          (ualink_tl_transaction)
//   tl_rx_ap      -> rebuilt TL Flits          (ualink_dl_tl_flit)
//   dl_tx_ap      -> DL Flits for the PL       (ualink_dl_flit)
//   dl_rx_export  <- DL Flits from the PL      (ualink_dl_flit)
//
// The integration team creates the endpoints and connects them, for example:
//   dl_a.dl_tx_ap.connect(dl_b.dl_rx_export);
//   dl_b.dl_tx_ap.connect(dl_a.dl_rx_export);
//
// Objects must not be changed after they were written to a port. Clone them.
// ----------------------------------------------------------------------------
class ualink_dl_env extends uvm_env;

  `uvm_component_utils(ualink_dl_env)

  ualink_dl_config cfg;

  uvm_analysis_export #(ualink_tl_transaction) tl_tx_export;
  uvm_analysis_port   #(ualink_dl_tl_flit)     tl_rx_ap;
  uvm_analysis_port   #(ualink_dl_flit)        dl_tx_ap;
  uvm_analysis_export #(ualink_dl_flit)        dl_rx_export;

  ualink_dl_tx_agent   tx_agent;
  ualink_dl_rx_agent   rx_agent;
  ualink_dl_tx_checker tx_checker;     // null when cfg.checker_enable is 0
  ualink_dl_coverage   coverage;       // null when cfg.coverage_enable is 0

  function new(string name = "ualink_dl_env", uvm_component parent = null);
    super.new(name, parent);
    tl_tx_export = new("tl_tx_export", this);
    tl_rx_ap     = new("tl_rx_ap", this);
    dl_tx_ap     = new("dl_tx_ap", this);
    dl_rx_export = new("dl_rx_export", this);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    string problem;
    super.build_phase(phase);
    if (cfg == null && !uvm_config_db#(ualink_dl_config)::get(this, "", "cfg", cfg)) begin
      cfg = ualink_dl_config::type_id::create("cfg");
      `uvm_info("DL_CFG", "no ualink_dl_config given, using the defaults", UVM_LOW)
    end
    problem = cfg.validate();
    if (problem != "") `uvm_fatal("DL_CFG", problem)

    tx_agent     = ualink_dl_tx_agent::type_id::create("tx_agent", this);
    rx_agent     = ualink_dl_rx_agent::type_id::create("rx_agent", this);
    tx_agent.cfg = cfg;
    rx_agent.cfg = cfg;
    if (cfg.checker_enable)  tx_checker = ualink_dl_tx_checker::type_id::create("tx_checker", this);
    if (cfg.coverage_enable) coverage   = ualink_dl_coverage::type_id::create("coverage", this);
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    tl_tx_export.connect(tx_agent.tl_export);
    tx_agent.dl_ap.connect(dl_tx_ap);
    dl_rx_export.connect(rx_agent.dl_export);
    rx_agent.tl_ap.connect(tl_rx_ap);
    if (tx_checker != null) begin
      tx_agent.accepted_ap.connect(tx_checker.tl_imp);
      tx_agent.dl_ap.connect(tx_checker.dl_imp);
    end
    if (coverage != null) begin
      tx_agent.dl_ap.connect(coverage.analysis_export);
      rx_agent.gate.cov = coverage;
    end
  endfunction

  // --------------------------------------------------------------------------
  // For tests and the integration team
  // --------------------------------------------------------------------------
  // Nothing is waiting, being packed or half received.
  virtual function bit is_idle();
    return tx_agent.is_idle() && rx_agent.is_idle();
  endfunction

  // Returns when the endpoint was idle for two DL Flit times.
  virtual task wait_idle();
    int unsigned idle_ticks = 0;
    while (idle_ticks < 20) begin
      #(cfg.tick_ps * 1ps);
      idle_ticks = is_idle() ? idle_ticks + 1 : 0;
    end
  endtask

  // The receiver stopped after an error and waits for reinit().
  virtual function bit is_halted();
    return rx_agent.is_halted();
  endfunction

  // Back to the state after start-up; flits still inside are lost. Stop the TL
  // traffic first, and call this for both ends of the link in the same time step.
  // Otherwise the sequence numbers of the two ends no longer match.
  virtual function void reinit();
    `uvm_info("DL_REINIT", "endpoint reinitialized", UVM_LOW)
    tx_agent.stop_threads();
    rx_agent.stop_threads();
    tx_agent.clear_fifos();
    rx_agent.clear_fifos();
    if (tx_checker != null) tx_checker.reset();
    if (coverage != null)   coverage.reset();
    tx_agent.start_threads();
    rx_agent.start_threads();
  endfunction

  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if (!tx_agent.is_idle())
      `uvm_error("DL_END", $sformatf("transmit path still holds TL Flits: %0d in tl_in_fifo, %0d in tl_tx_fifo",
                                     tx_agent.tl_in_fifo.used(), tx_agent.tl_tx_fifo.used()))
    if (!rx_agent.is_idle())
      `uvm_error("DL_END", "receive path still holds an incomplete TL Flit or unread DL Flits")
    if (tx_checker != null && !tx_checker.is_idle())
      `uvm_error("DL_END", "accepted TL Flits are missing from the transmitted DL Flits")
  endfunction

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("DL_STATS", $sformatf("TX: %0d TL Flits in %0d DL Flits, %0d TL items rejected, tl_in_fifo peak %0d",
                                    tx_agent.packer.n_tl_flits, tx_agent.packer.n_dl_flits,
                                    tx_agent.adapter.n_rejected, tx_agent.max_tl_in_level), UVM_LOW)
    `uvm_info("DL_STATS", $sformatf("RX: %0d TL Flits from %0d good DL Flits, %0d CRC / %0d header / %0d sequence errors, %0d NOP, %0d dropped%s",
                                    rx_agent.unpacker.n_tl_flits, rx_agent.gate.n_good, rx_agent.gate.n_bad_crc,
                                    rx_agent.gate.n_bad_hdr, rx_agent.gate.n_bad_seq, rx_agent.gate.n_nop,
                                    rx_agent.gate.n_dropped, is_halted() ? ", HALTED" : ""), UVM_LOW)
  endfunction

endclass: ualink_dl_env

`endif // UALINK_DL_ENV_SV
