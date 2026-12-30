`ifndef UALINK_DL_BACK_TO_BACK_ENV_SV
`define UALINK_DL_BACK_TO_BACK_ENV_SV

// ----------------------------------------------------------------------------
// Two independent DL endpoints, connected through two link models:
//
//   src_a -> dl_a -> link_ab -> dl_b -> sb_ab
//   src_b -> dl_b -> link_ba -> dl_a -> sb_ba
// ----------------------------------------------------------------------------
class ualink_dl_back_to_back_env extends uvm_env;

  `uvm_component_utils(ualink_dl_back_to_back_env)

  ualink_dl_env           dl_a,    dl_b;
  ualink_dl_dummy_tl_src  src_a,   src_b;
  ualink_dl_tb_link       link_ab, link_ba;
  ualink_dl_tb_scoreboard sb_ab,   sb_ba;
  ualink_dl_tb_recorder   rec_a,   rec_b;

  function new(string name = "ualink_dl_back_to_back_env", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    dl_a    = ualink_dl_env::type_id::create("dl_a", this);
    dl_b    = ualink_dl_env::type_id::create("dl_b", this);
    src_a   = ualink_dl_dummy_tl_src::type_id::create("src_a", this);
    src_b   = ualink_dl_dummy_tl_src::type_id::create("src_b", this);
    link_ab = ualink_dl_tb_link::type_id::create("link_ab", this);
    link_ba = ualink_dl_tb_link::type_id::create("link_ba", this);
    sb_ab   = ualink_dl_tb_scoreboard::type_id::create("sb_ab", this);
    sb_ba   = ualink_dl_tb_scoreboard::type_id::create("sb_ba", this);
    rec_a   = ualink_dl_tb_recorder::type_id::create("rec_a", this);
    rec_b   = ualink_dl_tb_recorder::type_id::create("rec_b", this);
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    // A to B
    src_a.flit_ap.connect(dl_a.tl_tx_export);
    src_a.exp_ap.connect(sb_ab.exp_imp);
    dl_a.dl_tx_ap.connect(link_ab.analysis_export);
    dl_a.dl_tx_ap.connect(rec_a.analysis_export);
    link_ab.out_ap.connect(dl_b.dl_rx_export);
    dl_b.tl_rx_ap.connect(sb_ab.act_imp);
    // B to A
    src_b.flit_ap.connect(dl_b.tl_tx_export);
    src_b.exp_ap.connect(sb_ba.exp_imp);
    dl_b.dl_tx_ap.connect(link_ba.analysis_export);
    dl_b.dl_tx_ap.connect(rec_b.analysis_export);
    link_ba.out_ap.connect(dl_a.dl_rx_export);
    dl_a.tl_rx_ap.connect(sb_ba.act_imp);
  endfunction

  virtual task wait_idle();
    fork
      dl_a.wait_idle();
      dl_b.wait_idle();
    join
  endtask

  // Both ends together, see ualink_dl_env::reinit()
  virtual function void reinit();
    dl_a.reinit();
    dl_b.reinit();
    link_ab.restart();
    link_ba.restart();
  endfunction

endclass: ualink_dl_back_to_back_env

`endif // UALINK_DL_BACK_TO_BACK_ENV_SV
