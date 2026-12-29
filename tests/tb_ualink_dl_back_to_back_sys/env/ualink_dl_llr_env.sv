`ifndef UALINK_DL_LLR_ENV_SV
`define UALINK_DL_LLR_ENV_SV

typedef class ualink_dl_llr_env;

// Keeps every link state change of one endpoint
class ualink_dl_tb_status_rec extends uvm_subscriber #(ualink_dl_link_status);

  `uvm_component_utils(ualink_dl_tb_status_rec)

  ualink_dl_llr_env     env;
  bit                   at_b;
  ualink_dl_link_status changes[$];

  function new(string name = "ualink_dl_tb_status_rec", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  extern virtual function void write(ualink_dl_link_status t);

endclass: ualink_dl_tb_status_rec

// ----------------------------------------------------------------------------
// The back-to-back bench for Release 2: codeword links, and a small model of the RS
// that only creates indications. It replaces ualink_dl_back_to_back_env and
// ualink_dl_tb_link by factory overrides, see ualink_dl_llr_base_test.
//
// In all functions the argument b selects endpoint B, otherwise it is A.
// ----------------------------------------------------------------------------
class ualink_dl_llr_env extends ualink_dl_back_to_back_env;

  `uvm_component_utils(ualink_dl_llr_env)

  ualink_dl_tb_cw_link    cw_ab,  cw_ba;       // link_ab and link_ba
  ualink_dl_tb_slot_info  slot_a, slot_b;
  ualink_dl_tb_status_rec stat_a, stat_b;
  ualink_dl_tb_ack_watch  watch_ab, watch_ba;  // payload A to B with the Acks of B, and reverse
  uvm_analysis_port #(ualink_dl_rs_item) rs_a_ap, rs_b_ap;

  protected bit m_active[2];                   // in DL NOP or DL Up

  function new(string name = "ualink_dl_llr_env", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!$cast(cw_ab, link_ab) || !$cast(cw_ba, link_ba)) `uvm_fatal("DL_ENV", "the links are not ualink_dl_tb_cw_link")
    slot_a         = ualink_dl_tb_slot_info::type_id::create("slot_a");
    slot_b         = ualink_dl_tb_slot_info::type_id::create("slot_b");
    dl_a.slot_info = slot_a;
    dl_b.slot_info = slot_b;
    stat_a         = ualink_dl_tb_status_rec::type_id::create("stat_a", this);
    stat_b         = ualink_dl_tb_status_rec::type_id::create("stat_b", this);
    stat_a.env     = this;
    stat_b.env     = this;
    stat_b.at_b    = 1;
    watch_ab       = ualink_dl_tb_ack_watch::type_id::create("watch_ab", this);
    watch_ba       = ualink_dl_tb_ack_watch::type_id::create("watch_ba", this);
    rs_a_ap        = new("rs_a_ap", this);
    rs_b_ap        = new("rs_b_ap", this);
  endfunction

  virtual function void connect_phase(uvm_phase phase);
    super.connect_phase(phase);
    cw_ab.rs_ap.connect(dl_b.rs_ind_export);
    cw_ba.rs_ap.connect(dl_a.rs_ind_export);
    rs_a_ap.connect(dl_a.rs_ind_export);
    rs_b_ap.connect(dl_b.rs_ind_export);
    dl_a.dl_tx_ap.connect(watch_ab.sent_imp);
    cw_ab.out_ap.connect(watch_ab.arrived_imp);
    dl_b.dl_tx_ap.connect(watch_ab.ack_sent_imp);
    cw_ba.out_ap.connect(watch_ab.ack_arrived_imp);
    dl_b.dl_tx_ap.connect(watch_ba.sent_imp);
    cw_ba.out_ap.connect(watch_ba.arrived_imp);
    dl_a.dl_tx_ap.connect(watch_ba.ack_sent_imp);
    cw_ab.out_ap.connect(watch_ba.ack_arrived_imp);
    dl_a.link_status_ap.connect(stat_a.analysis_export);
    dl_b.link_status_ap.connect(stat_b.analysis_export);
  endfunction

  virtual function void set_interleave(int unsigned n);
    slot_a.interleave = n;
    slot_b.interleave = n;
    cw_ab.interleave  = n;
    cw_ba.interleave  = n;
  endfunction

  virtual function ualink_dl_env dl(bit b);
    return b ? dl_b : dl_a;
  endfunction

  virtual function ualink_dl_state_e state(bit b);
    ualink_dl_env d = dl(b);
    return d.link_state.get_state();
  endfunction

  // --------------------------------------------------------------------------
  // RS model
  // --------------------------------------------------------------------------
  virtual function void rs_indicate(bit b, ualink_dl_rs_ind_e kind);
    ualink_dl_rs_item item = ualink_dl_rs_item::type_id::create("rs");
    item.kind = kind;
    if (b) rs_b_ap.write(item);
    else   rs_a_ap.write(item);
  endfunction

  // A local fault at one end is a remote fault at the other (spec 6.7.1.1).
  virtual function void local_fault(bit b);
    rs_indicate(b,  UALINK_DL_RS_LOCAL_FAULT);
    rs_indicate(!b, UALINK_DL_RS_REMOTE_FAULT);
  endfunction

  virtual function void clear_fault();
    rs_indicate(0, UALINK_DL_RS_NO_FAULT);
    rs_indicate(1, UALINK_DL_RS_NO_FAULT);
  endfunction

  // --------------------------------------------------------------------------
  // The scoreboards have to know which TL Flits a link down may lose.
  // --------------------------------------------------------------------------
  virtual function void on_status(bit b, ualink_dl_link_status status);
    if (status.from_state == UALINK_DL_UP) begin
      if (b) sb_ba.mark_lost();
      else   sb_ab.mark_lost();
    end
    m_active[b] = status.to_state inside {UALINK_DL_NOP, UALINK_DL_UP};
    watch_ab.set_active(m_active[0] && m_active[1]);
    watch_ba.set_active(m_active[0] && m_active[1]);
    if (!m_active[0] && !m_active[1]) begin
      sb_ab.drop_marked();
      sb_ba.drop_marked();
    end
  endfunction

  // --------------------------------------------------------------------------
  // Waiting. Every wait has a limit, so a test never hangs.
  // --------------------------------------------------------------------------
  virtual task wait_slots(int unsigned n);
    repeat (n) #(cw_ab.slot_ps * 1ps);
  endtask

  virtual task wait_state(bit b, ualink_dl_state_e s, int unsigned max_slots = 200);
    repeat (max_slots) begin
      if (state(b) == s) return;
      wait_slots(1);
    end
    `uvm_error("DL_WAIT", $sformatf("DL %s is in %s, not in %s after %0d flit times", b ? "B" : "A",
                                    state_name(state(b)), state_name(s), max_slots))
  endtask

  virtual task wait_up();
    wait_state(0, UALINK_DL_UP);
    wait_state(1, UALINK_DL_UP);
  endtask

  static function string state_name(ualink_dl_state_e s);
    return s.name();
  endfunction

  virtual task wait_idle();
    int unsigned idle = 0;
    repeat (20000) begin
      wait_slots(1);
      idle = (dl_a.is_idle() && dl_b.is_idle() && cw_ab.n_payload() == 0 && cw_ba.n_payload() == 0) ? idle + 1 : 0;
      if (idle == 3) return;
    end
    `uvm_error("DL_WAIT", "the traffic did not end within 20000 flit times")
  endtask

  // Both ends in DL Idle and nothing left on the link: a new start is safe (Q2).
  virtual task wait_quiet();
    wait_state(0, UALINK_DL_IDLE);
    wait_state(1, UALINK_DL_IDLE);
    while (cw_ab.has_flits() || cw_ba.has_flits()) wait_slots(1);
    wait_slots(2);
  endtask

  virtual function void enable_both();
    dl_a.enable();
    dl_b.enable();
  endfunction

  virtual function void reinit();
    m_active[0] = 0;
    m_active[1] = 0;
    watch_ab.set_active(0);
    watch_ba.set_active(0);
    super.reinit();
  endfunction

endclass: ualink_dl_llr_env

function void ualink_dl_tb_status_rec::write(ualink_dl_link_status t);
  changes.push_back(t);
  env.on_status(at_b, t);
endfunction

`endif // UALINK_DL_LLR_ENV_SV
