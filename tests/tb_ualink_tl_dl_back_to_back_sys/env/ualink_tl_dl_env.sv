`ifndef UALINK_TL_DL_ENV_SV
`define UALINK_TL_DL_ENV_SV

// ----------------------------------------------------------------------------
// The UPLI/TL environment with one DL endpoint below each TL:
//
//   TL-A -> tl_link_a2b -> dl_a -> pl_a2b -> dl_b -> tl_link_a2b -> TL-B
//   TL-B -> tl_link_b2a -> dl_b -> pl_b2a -> dl_a -> tl_link_b2a -> TL-A
//
// ualink_tl_dl_top overrides ualink_upli_basic_env with this class, so every test of
// the UPLI/TL test bench runs over the DL without being changed.
//
//   +DL_RELEASE2          DL with link level replay (cfg.llr_enable), and the codeword link
//                         model in place of ualink_dl_tb_link
//   +DL_CORRUPT_FLIT=<n>  inverts one bit of DL Flit n of A -> B. Release 1 has no
//                         replay, so this run MUST FAIL with DL_RX_CRC. In Release 2 it
//                         is payload flit n, and the run must pass.
//   +DL_CORRUPT_RATE=<n>  Release 2: CRC errors in n of 1000 DL Flits, both directions
//   +DL_DELAY=<n>         Release 2: n more flit times on the link, default 2
// ----------------------------------------------------------------------------
class ualink_tl_dl_env extends ualink_upli_basic_env;

  `uvm_component_utils(ualink_tl_dl_env)

  ualink_dl_env     dl_a,        dl_b;
  ualink_dl_tb_link pl_a2b,      pl_b2a;        // stand in for the PL
  ualink_tl_dl_link dl_link_a2b, dl_link_b2a;   // tl_link_a2b, tl_link_b2a

  // Release 2
  bit                   release2;
  ualink_dl_config      dl_cfg;
  ualink_dl_tb_cw_link  cw_a2b,      cw_b2a;    // pl_a2b, pl_b2a
  protected bit         m_drain_done;

  function new(string name = "ualink_tl_dl_env", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    set_inst_override_by_type("tl_link_a2b", ualink_tl_link::get_type(), ualink_tl_dl_link::get_type());
    set_inst_override_by_type("tl_link_b2a", ualink_tl_link::get_type(), ualink_tl_dl_link::get_type());
    super.build_phase(phase);
    if (tl_passthrough)
      `uvm_fatal("TL_DL", "+TL_PASSTHROUGH sends no FLITs, so there is nothing for the DL to carry")
    if (!$cast(dl_link_a2b, tl_link_a2b) || !$cast(dl_link_b2a, tl_link_b2a))
      `uvm_fatal("TL_DL", "tl_link_a2b and tl_link_b2a must be of type ualink_tl_dl_link")
    release2 = $test$plusargs("DL_RELEASE2");
    if (release2) begin
      dl_cfg            = ualink_dl_config::type_id::create("dl_cfg");
      dl_cfg.llr_enable = 1;
      uvm_config_db#(ualink_dl_config)::set(this, "dl_*", "cfg", dl_cfg);
      set_inst_override_by_type("pl_*", ualink_dl_tb_link::get_type(), ualink_dl_tb_cw_link::get_type());
    end
    dl_a   = ualink_dl_env::type_id::create("dl_a", this);
    dl_b   = ualink_dl_env::type_id::create("dl_b", this);
    pl_a2b = ualink_dl_tb_link::type_id::create("pl_a2b", this);
    pl_b2a = ualink_dl_tb_link::type_id::create("pl_b2a", this);
    void'($value$plusargs("DL_CORRUPT_FLIT=%d", pl_a2b.corrupt_nth));
    if (release2) begin
      int unsigned rate = 0, delay = 2;
      if (!$cast(cw_a2b, pl_a2b) || !$cast(cw_b2a, pl_b2a)) `uvm_fatal("TL_DL", "the links are not ualink_dl_tb_cw_link")
      void'($value$plusargs("DL_CORRUPT_RATE=%d", rate));
      void'($value$plusargs("DL_DELAY=%d", delay));
      cw_a2b.corrupt_rate = rate;
      cw_b2a.corrupt_rate = rate;
      cw_a2b.delay_slots  = delay;
      cw_b2a.delay_slots  = delay;
    end
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    // A to B
    dl_link_a2b.to_dl_ap.connect(dl_a.tl_tx_export);
    dl_a.dl_tx_ap.connect(pl_a2b.analysis_export);
    pl_a2b.out_ap.connect(dl_b.dl_rx_export);
    dl_b.tl_rx_ap.connect(dl_link_a2b.from_dl_imp);
    // B to A
    dl_link_b2a.to_dl_ap.connect(dl_b.tl_tx_export);
    dl_b.dl_tx_ap.connect(pl_b2a.analysis_export);
    pl_b2a.out_ap.connect(dl_a.dl_rx_export);
    dl_a.tl_rx_ap.connect(dl_link_b2a.from_dl_imp);
    if (release2) begin
      cw_a2b.rs_ap.connect(dl_b.rs_ind_export);
      cw_b2a.rs_ap.connect(dl_a.rs_ind_export);
    end
  endfunction

  // A UPLI reset also restarts the TLs and the links, so both DL ends restart with
  // them. A and B have the same reset in ualink_upli_top.
  virtual task run_phase(uvm_phase phase);
    super.run_phase(phase);
    wait (tl_cfg.upli_vif.upli_resetn === 1'b1);
    forever begin
      @(negedge tl_cfg.upli_vif.upli_resetn);
      dl_a.reinit();
      dl_b.reinit();
      pl_a2b.restart();
      pl_b2a.restart();
    end
  endtask

  // Release 2: a UPLI test ends with its last response. The last FLITs, usually credits,
  // may still be on the way or wait for a replay or an Ack then. This keeps the run phase
  // open until everything has arrived, for 20 us at most; check_phase reports the rest.
  virtual function void phase_ready_to_end(uvm_phase phase);
    if (phase.get_name() != "run" || !release2 || m_drain_done || is_quiet()) return;
    phase.raise_objection(this, "DL traffic");
    fork
      drain(phase);
    join_none
  endfunction

  protected virtual task drain(uvm_phase phase);
    int unsigned quiet = 0;
    for (int i = 0; i < 2000 && quiet < 5; i++) begin
      #10ns;
      quiet = is_quiet() ? quiet + 1 : 0;
    end
    if (quiet < 5) m_drain_done = 1;
    phase.drop_objection(this, "DL traffic");
  endtask

  protected virtual function bit is_quiet();
    return dl_a.is_idle() && dl_b.is_idle() && cw_a2b.n_payload() == 0 && cw_b2a.n_payload() == 0 &&
           dl_link_a2b.is_empty() && dl_link_b2a.is_empty();
  endfunction

  virtual function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    check_delivered(dl_link_a2b, dl_a, dl_b);
    check_delivered(dl_link_b2a, dl_b, dl_a);
  endfunction

  // With both DL ends idle no FLIT may be missing.
  protected virtual function void check_delivered(ualink_tl_dl_link link, ualink_dl_env snd, ualink_dl_env rcv);
    if (snd.is_idle() && rcv.is_idle() && link.num_in_dl() != 0)
      `uvm_error("TL_DL", $sformatf("%0d FLIT(s) of %s were not delivered by the DL", link.num_in_dl(), link.get_name()))
  endfunction

  virtual function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    // "make regress" looks for this line
    `uvm_info("TL_DL", $sformatf("FLITs through the DL: %0d (%0d A to B, %0d B to A)",
                                 dl_link_a2b.n_through_dl + dl_link_b2a.n_through_dl,
                                 dl_link_a2b.n_through_dl, dl_link_b2a.n_through_dl), UVM_LOW)
    if (release2)
      `uvm_info("TL_DL", $sformatf("Release 2: %0d DL Flits corrupted, %0d replays", cw_a2b.n_corrupted + cw_b2a.n_corrupted,
                                   dl_a.tx_agent.tx_ctrl.n_replays + dl_b.tx_agent.tx_ctrl.n_replays), UVM_LOW)
  endfunction

endclass: ualink_tl_dl_env

`endif // UALINK_TL_DL_ENV_SV
