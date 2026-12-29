`ifndef UALINK_DL_LINK_STATE_SV
`define UALINK_DL_LINK_STATE_SV

// ----------------------------------------------------------------------------
// DL link states (spec 6.7.1, Figure 6-23)
//
//   DL Fault -> DL Idle   the RS indicates no fault
//   DL Idle  -> DL NOP    enabled by the higher layer
//   DL NOP   -> DL Up     ten NOP Flits sent and two consecutive DL Flits received
//   DL Up    -> DL Idle   four consecutive control flits, error containment,
//                         or ack timeout
//   any      -> DL Fault  local or remote fault, or reset
//
// The inputs are only recorded. ualink_dl_slot_engine calls update() once per flit
// time, and only there the state changes, by one transition at most.
//
// Assumptions (specification is silent):
//   Q14  Flits with a CRC error count as received. A control flit restarts the count.
//   Q15  The enable is an event. It is used up by DL Idle -> DL NOP, so a new one is
//        needed after every link down.
// ----------------------------------------------------------------------------
class ualink_dl_link_state extends uvm_component;

  `uvm_component_utils(ualink_dl_link_state)

  ualink_dl_config cfg;

  protected ualink_dl_state_e  m_state = UALINK_DL_FAULT;
  protected ualink_dl_rs_ind_e m_rs    = UALINK_DL_RS_NO_FAULT;    // last fault status
  protected bit                m_fault_seen;       // since the last update()
  protected ualink_dl_rs_ind_e m_fault_kind;
  protected bit                m_enable;
  protected bit                m_containment;
  protected bit                m_ack_timeout;
  protected int unsigned       m_nops_sent;        // in DL NOP
  protected int unsigned       m_flits_rcvd;       // consecutive
  protected int unsigned       m_ctrl_flits;       // consecutive

  function new(string name = "ualink_dl_link_state", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  // Reset. The fault status of the RS stays known.
  virtual function void clear_state();
    m_state       = UALINK_DL_FAULT;
    m_fault_seen  = 0;
    m_enable      = cfg.auto_enable;
    m_containment = 0;
    m_ack_timeout = 0;
    m_nops_sent   = 0;
    m_flits_rcvd  = 0;
    m_ctrl_flits  = 0;
  endfunction

  virtual function ualink_dl_state_e get_state();
    return m_state;
  endfunction

  virtual function bit is_up();
    return m_state == UALINK_DL_UP;
  endfunction

  // DL Flits are sent and received
  virtual function bit is_active();
    return m_state == UALINK_DL_NOP || m_state == UALINK_DL_UP;
  endfunction

  // --------------------------------------------------------------------------
  // Inputs
  // --------------------------------------------------------------------------
  virtual function void enable();
    if (is_active()) `uvm_info("DL_LINK", {"enable ignored in state ", m_state.name()}, UVM_LOW)
    else             m_enable = 1;
  endfunction

  virtual function void error_containment();
    if (m_state == UALINK_DL_UP) m_containment = 1;
    else `uvm_info("DL_LINK", {"error containment event ignored in state ", m_state.name()}, UVM_LOW)
  endfunction

  // Tx_ack_counter reached 0 (6.6.6.8)
  virtual function void ack_timeout();
    m_ack_timeout = 1;
  endfunction

  virtual function void rs_indication(ualink_dl_rs_ind_e kind);
    case (kind)
      UALINK_DL_RS_CTRL_FLIT: begin
        m_ctrl_flits++;
        m_flits_rcvd = 0;
      end
      UALINK_DL_RS_NO_FAULT: m_rs = kind;
      default: begin
        m_rs         = kind;
        m_fault_kind = kind;
        m_fault_seen = 1;
      end
    endcase
  endfunction

  virtual function void flit_received();
    m_flits_rcvd++;
    m_ctrl_flits = 0;
  endfunction

  virtual function void nop_sent();
    m_nops_sent++;
  endfunction

  // --------------------------------------------------------------------------
  // Returns 1 when the state changed. A fault has priority over everything else.
  // --------------------------------------------------------------------------
  virtual function bit update(output ualink_dl_state_e from_state, output ualink_dl_link_reason_e reason);
    ualink_dl_state_e next = m_state;
    from_state = m_state;
    reason     = UALINK_DL_WHY_RESET;

    if (m_rs != UALINK_DL_RS_NO_FAULT || m_fault_seen) begin
      next   = UALINK_DL_FAULT;
      reason = (m_fault_kind == UALINK_DL_RS_LOCAL_FAULT) ? UALINK_DL_WHY_LOCAL_FAULT : UALINK_DL_WHY_REMOTE_FAULT;
    end
    else case (m_state)
      UALINK_DL_FAULT: begin
        next   = UALINK_DL_IDLE;
        reason = UALINK_DL_WHY_NO_FAULT;
      end
      UALINK_DL_IDLE: if (m_enable) begin
        next     = UALINK_DL_NOP;
        reason   = UALINK_DL_WHY_ENABLED;
        m_enable = 0;
      end
      UALINK_DL_NOP: if (m_nops_sent >= UALINK_DL_UP_NOPS_SENT && m_flits_rcvd >= UALINK_DL_UP_FLITS_RCVD) begin
        next   = UALINK_DL_UP;
        reason = UALINK_DL_WHY_FLITS;
      end
      default: begin
        if (m_containment) begin
          next   = UALINK_DL_IDLE;
          reason = UALINK_DL_WHY_CONTAINMENT;
        end
        else if (m_ack_timeout) begin
          next   = UALINK_DL_IDLE;
          reason = UALINK_DL_WHY_ACK_TIMEOUT;
        end
        else if (m_ctrl_flits >= UALINK_DL_DOWN_CTRL_FLITS) begin
          next   = UALINK_DL_IDLE;
          reason = UALINK_DL_WHY_CTRL_FLITS;
        end
      end
    endcase

    m_fault_seen  = 0;
    m_containment = 0;
    m_ack_timeout = 0;
    if (next == m_state) return 0;

    if (next == UALINK_DL_NOP) begin        // count only what happens in DL NOP
      m_nops_sent  = 0;
      m_flits_rcvd = 0;
    end
    m_state = next;
    return 1;
  endfunction

endclass: ualink_dl_link_state

`endif // UALINK_DL_LINK_STATE_SV
