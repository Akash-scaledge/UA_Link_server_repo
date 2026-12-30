`ifndef UALINK_PORT_LINK_SV
`define UALINK_PORT_LINK_SV

// ----------------------------------------------------------------------------
// ualink_port_link : the link from one port to its partner, one direction
//
//   sender's TL -> tl_link -> sender's DL -> pl -> receiver's DL -> tl_link -> receiver's TL
//
// pl stands in for the PL. tl_link compares the FLITs that come out of the DL with the
// ones that went in, and gives them to the TL, one per clock.
// ----------------------------------------------------------------------------
class ualink_port_link extends uvm_component;

  `uvm_component_utils(ualink_port_link)

  // Set by ualink_upli_basic_env before build_phase
  ualink_port_config            cfg;               // of the sending port
  virtual ualink_upli_interface vif;               // clock and reset of the sender
  string                        snd_label, rcv_label;   // "A", "B"
  string                        dir;               // "a2b", for the instance names
  string                        log_suffix;        // "A2B.log"

  ualink_tl_link        tl_link;
  ualink_dl_tb_cw_link  pl;
  ualink_dl_flit_logger dl_log;                    // [dl-log] every DL Flit

  // FLITs from the receiver's DL
  uvm_analysis_imp #(ualink_dl_tl_flit, ualink_port_link) from_dl_imp;

  protected ualink_tl_core m_snd_core, m_rcv_core;
  protected ualink_dl_env  m_snd_dl,   m_rcv_dl;

  function new(string name = "ualink_port_link", uvm_component parent = null);
    super.new(name, parent);
    from_dl_imp = new("from_dl_imp", this);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    int unsigned flit_time_ps = UALINK_DL_TICKS_PER_FLIT * cfg.dl_cfg.tick_ps;
    super.build_phase(phase);
    tl_link           = ualink_tl_link::type_id::create({"tl_link_", dir}, this);
    tl_link.vif       = vif;
    tl_link.file_name = {"tl_", log_suffix};
    tl_link.use_dl    = 1;

    pl              = ualink_dl_tb_cw_link::type_id::create({"pl_", dir}, this);
    pl.slot_ps      = flit_time_ps;
    pl.interleave   = cfg.dl_cfg.cw_interleave;
    pl.delay_slots  = cfg.link_delay;
    pl.corrupt_rate = cfg.corrupt_rate;
    pl.corrupt_nth  = cfg.corrupt_nth;

    dl_log              = ualink_dl_flit_logger::type_id::create({"dl_log_", dir}, this);
    dl_log.snd_name     = {"DL-", snd_label};
    dl_log.rcv_name     = {"DL-", rcv_label};
    dl_log.file_name    = {"dl_", log_suffix};
    dl_log.flit_time_ps = flit_time_ps;
  endfunction

  // Called once by the env in connect_phase
  virtual function void connect_ports(ualink_tl_core snd_core, ualink_dl_env snd_dl,
                                      ualink_tl_core rcv_core, ualink_dl_env rcv_dl);
    m_snd_core = snd_core;
    m_rcv_core = rcv_core;
    m_snd_dl   = snd_dl;
    m_rcv_dl   = rcv_dl;
    // TL
    snd_core.tx_transactor.flit_ap.connect(tl_link.flit_export);
    tl_link.flit_ap.connect(rcv_core.rx_transactor.flit_export);
    // DL
    tl_link.to_dl_ap.connect(snd_dl.tl_tx_export);
    snd_dl.dl_tx_ap.connect(pl.analysis_export);
    pl.out_ap.connect(rcv_dl.dl_rx_export);
    pl.rs_ap.connect(rcv_dl.rs_ind_export);
    rcv_dl.tl_rx_ap.connect(from_dl_imp);
    // [dl-log]
    snd_dl.tx_agent.dl_ap.connect(dl_log.sent_imp);
    pl.out_ap.connect(dl_log.arrived_imp);
    rcv_dl.rx_agent.rx_ctrl.good_ap.connect(dl_log.accepted_imp);
    snd_dl.link_status_ap.connect(dl_log.snd_state_imp);
    rcv_dl.link_status_ap.connect(dl_log.rcv_state_imp);
  endfunction

  virtual function void write(ualink_dl_tl_flit f);
    tl_link.from_dl(f.data, f.msg, f.err);
  endfunction

  // The link starts again after a UPLI reset, with the DLs at both ends
  virtual function void restart();
    pl.restart();
    dl_log.restart();
  endfunction

  virtual function bit is_quiet();
    return m_snd_dl.is_idle() && m_rcv_dl.is_idle() && pl.n_payload() == 0 && tl_link.is_empty();
  endfunction

  // End of test: no packet may be half received, all TL credits must be accounted for, and
  // with both DL ends idle no FLIT may be missing
  virtual function void check_link(ualink_port_link reverse);
    tl_link.check_direction(m_snd_core, m_rcv_core, reverse.tl_link);
    if (m_snd_dl.is_idle() && m_rcv_dl.is_idle() && tl_link.num_in_dl() != 0)
      `uvm_error("TL_DL", $sformatf("%0d FLIT(s) of %s were not delivered by the DL", tl_link.num_in_dl(), tl_link.get_name()))
  endfunction

endclass: ualink_port_link

`endif // UALINK_PORT_LINK_SV
