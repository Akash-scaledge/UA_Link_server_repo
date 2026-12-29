`ifndef UALINK_DL_SLOT_ENGINE_SV
`define UALINK_DL_SLOT_ENGINE_SV

// ----------------------------------------------------------------------------
// The only thread that changes protocol state in Release 2 mode. Once per flit time
// it runs these steps, in this order:
//
//   1. process received DL Flits and RS indications, in the order of arrival
//   2. ack timer
//   3. update the link state; clear both directions when the link goes down
//   4. choose source and header, add the CRC and send        (ualink_dl_tx_ctrl)
//   5. pack the next payload during the rest of the flit time
//
// Steps 1 to 4 take no simulation time, so nothing can change in between.
// ----------------------------------------------------------------------------
class ualink_dl_slot_engine extends ualink_dl_worker;

  `uvm_component_utils(ualink_dl_slot_engine)

  // set by ualink_dl_env
  ualink_dl_tx_agent     tx_agent;
  ualink_dl_rx_agent     rx_agent;
  ualink_dl_link_state   link_state;
  ualink_dl_slot_info    slot_info;
  ualink_dl_llr_checker  checker_llr;    // or null
  ualink_dl_coverage     coverage;       // or null
  ualink_dl_llr_coverage llr_coverage;   // or null

  uvm_analysis_port #(ualink_dl_link_status) status_ap;

  // statistics
  int unsigned n_slots;
  int unsigned n_ignored;                // DL Flits received in DL Fault or DL Idle
  int unsigned n_lost;                   // accepted TL Flits not acknowledged at link down

  function new(string name = "ualink_dl_slot_engine", uvm_component parent = null);
    super.new(name, parent);
    status_ap = new("status_ap", this);
  endfunction

  virtual task run_phase(uvm_phase phase);
    if (cfg.llr_enable) super.run_phase(phase);
  endtask

  virtual task main_loop();
    ualink_dl_flit flit;
    bit            filled;
    int unsigned   n_tl;
    forever begin
      n_slots++;
      receive();
      if (link_state.is_up() && tx_agent.tx_ctrl.tick()) link_state.ack_timeout();
      update_link();
      transmit();
      tx_agent.tx_ctrl.check_rules(rx_agent.rx_ctrl.get_last_ack());
      if (link_state.is_up() && tx_agent.tx_ctrl.reserve()) begin
        tx_agent.packer.build_payload(flit, filled, n_tl);       // takes one flit time
        tx_agent.tx_ctrl.packing_done(filled, flit, n_tl);
      end
      else #(UALINK_DL_TICKS_PER_FLIT * cfg.tick_ps * 1ps);
    end
  endtask

  protected virtual function void receive();
    ualink_dl_flit    flit;
    ualink_dl_rs_item rs;
    rx_agent.rx_buffer.next_slot();
    while (rx_agent.rx_queue.pop(flit, rs)) begin
      if (rs != null) link_state.rs_indication(rs.kind);
      else begin
        link_state.flit_received();
        if (link_state.is_active()) rx_agent.rx_ctrl.process(flit);
        else                        n_ignored++;                 // assumption Q19
      end
    end
  endfunction

  protected virtual function void update_link();
    ualink_dl_link_status status;
    ualink_dl_state_e     from_state;
    ualink_dl_link_reason_e reason;
    bit                   was_active = link_state.is_active();
    if (!link_state.update(from_state, reason)) return;
    status            = ualink_dl_link_status::type_id::create("status");
    status.from_state = from_state;
    status.to_state   = link_state.get_state();
    status.reason     = reason;
    if (!was_active && link_state.is_active() && checker_llr != null) checker_llr.start_session();
    if (link_state.is_up()) tx_agent.tx_ctrl.arm_ack_timer();
    if (was_active && !link_state.is_active()) status.n_lost = end_session(from_state == UALINK_DL_UP);
    if (llr_coverage != null) llr_coverage.sample_link(status);
    `uvm_info("DL_LINK", $sformatf("%s%s", status.convert2string(),
                                   status.n_lost ? $sformatf(", %0d accepted TL Flits not acknowledged", status.n_lost) : ""), UVM_LOW)
    status_ap.write(status);
  endfunction

  // Link down: both directions go back to their default values and everything that
  // was accepted is dropped (assumption Q2). Returns the number of accepted TL Flits
  // that were not acknowledged.
  protected virtual function int unsigned end_session(bit was_up);
    end_session = tx_agent.end_session(was_up);
    rx_agent.end_session();
    if (checker_llr != null) checker_llr.end_session(was_up);
    if (coverage != null)    coverage.reset();
    n_lost += end_session;
  endfunction

  protected virtual function void transmit();
    bit          blocked;
    int unsigned group;
    slot_info.next_slot(blocked, group);
    if (blocked || !link_state.is_active()) return;
    if (tx_agent.tx_ctrl.send(link_state.is_up(), rx_agent.rx_ctrl.get_last_seq(), group)) link_state.nop_sent();
  endfunction

endclass: ualink_dl_slot_engine

`endif // UALINK_DL_SLOT_ENGINE_SV
