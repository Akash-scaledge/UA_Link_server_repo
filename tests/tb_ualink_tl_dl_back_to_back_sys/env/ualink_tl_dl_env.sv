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
//   +DL_CORRUPT_FLIT=<n>  inverts one bit of DL Flit n of A -> B. Release 1 has no
//                         replay, so this run MUST FAIL with DL_RX_CRC.
// ----------------------------------------------------------------------------
class ualink_tl_dl_env extends ualink_upli_basic_env;

  `uvm_component_utils(ualink_tl_dl_env)

  ualink_dl_env     dl_a,        dl_b;
  ualink_dl_tb_link pl_a2b,      pl_b2a;        // stand in for the PL
  ualink_tl_dl_link dl_link_a2b, dl_link_b2a;   // tl_link_a2b, tl_link_b2a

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
    dl_a   = ualink_dl_env::type_id::create("dl_a", this);
    dl_b   = ualink_dl_env::type_id::create("dl_b", this);
    pl_a2b = ualink_dl_tb_link::type_id::create("pl_a2b", this);
    pl_b2a = ualink_dl_tb_link::type_id::create("pl_b2a", this);
    void'($value$plusargs("DL_CORRUPT_FLIT=%d", pl_a2b.corrupt_nth));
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
    end
  endtask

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
  endfunction

endclass: ualink_tl_dl_env

`endif // UALINK_TL_DL_ENV_SV
