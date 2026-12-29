`ifndef UALINK_DL_LLR_COVERAGE_SV
`define UALINK_DL_LLR_COVERAGE_SV

// ----------------------------------------------------------------------------
// Functional coverage of the Release 2 parts of one endpoint. It is only created
// when cfg.llr_enable is 1, so the Release 1 coverage figures do not change.
// ----------------------------------------------------------------------------
class ualink_dl_llr_coverage extends uvm_component;

  `uvm_component_utils(ualink_dl_llr_coverage)

  protected bit                     m_payload;
  protected bit [2:0]               m_op;
  protected bit [8:0]               m_seq_no;
  protected ualink_dl_state_e       m_from, m_to;
  protected ualink_dl_link_reason_e m_reason;
  protected int unsigned            m_removed;
  protected bit                     m_ack_in_range;
  protected int unsigned            m_used, m_depth;

  covergroup cg_tx;
    option.per_instance = 1;
    cp_source: coverpoint m_payload { bins nop = {0};  bins payload = {1}; }
    cp_header: coverpoint m_op {
      bins explicit_org = {UALINK_DL_OP_ORIGINAL};
      bins ack          = {UALINK_DL_OP_ACK};
    }
    cp_seq:    coverpoint m_seq_no { bins first = {1};  bins middle = {[2:510]};  bins last = {511}; }
    x_source_header: cross cp_source, cp_header;
    x_source_seq:    cross cp_source, cp_seq;
  endgroup

  covergroup cg_link;
    option.per_instance = 1;
    cp_change: coverpoint {m_from, m_to} {
      bins fault_idle = {{UALINK_DL_FAULT, UALINK_DL_IDLE}};
      bins idle_nop   = {{UALINK_DL_IDLE,  UALINK_DL_NOP}};
      bins nop_up     = {{UALINK_DL_NOP,   UALINK_DL_UP}};
      bins up_idle    = {{UALINK_DL_UP,    UALINK_DL_IDLE}};
      bins idle_fault = {{UALINK_DL_IDLE,  UALINK_DL_FAULT}};
      bins nop_fault  = {{UALINK_DL_NOP,   UALINK_DL_FAULT}};
      bins up_fault   = {{UALINK_DL_UP,    UALINK_DL_FAULT}};
    }
    cp_down_reason: coverpoint m_reason iff (m_from == UALINK_DL_UP) {
      bins local_fault  = {UALINK_DL_WHY_LOCAL_FAULT};
      bins remote_fault = {UALINK_DL_WHY_REMOTE_FAULT};
      bins ctrl_flits   = {UALINK_DL_WHY_CTRL_FLITS};
      bins containment  = {UALINK_DL_WHY_CONTAINMENT};
    }
  endgroup

  covergroup cg_ack;
    option.per_instance = 1;
    cp_removed: coverpoint m_removed { bins none = {0};  bins one = {1};  bins few = {[2:7]};  bins many = {[8:255]}; }
  endgroup

  covergroup cg_ack_ignored;
    option.per_instance = 1;
    cp_reason: coverpoint m_ack_in_range { bins out_of_range = {0};  bins never_sent = {1}; }
  endgroup

  covergroup cg_buffer;
    option.per_instance = 1;
    cp_used: coverpoint m_used { bins empty = {0};  bins one = {1};  bins more = {[2:255]}; }
    cp_free: coverpoint (m_depth - m_used) { bins full = {0};  bins one_free = {1};  bins more = {[2:255]}; }
  endgroup

  function new(string name = "ualink_dl_llr_coverage", uvm_component parent = null);
    super.new(name, parent);
    cg_tx   = new();
    cg_link = new();
    cg_ack         = new();
    cg_ack_ignored = new();
    cg_buffer      = new();
  endfunction

  virtual function void sample_tx(ualink_dl_flit_hdr_t hdr, bit [8:0] seq_no);
    m_payload = hdr.payload;
    m_op      = hdr.op;
    m_seq_no  = seq_no;
    cg_tx.sample();
  endfunction

  virtual function void sample_ack(int unsigned n_removed);
    m_removed = n_removed;
    cg_ack.sample();
  endfunction

  // in_range = 1: allowed by the formula of 6.6.6.3, but no such flit was sent
  virtual function void sample_ack_ignored(bit in_range);
    m_ack_in_range = in_range;
    cg_ack_ignored.sample();
  endfunction

  virtual function void sample_buffer(int unsigned used, int unsigned depth);
    m_used  = used;
    m_depth = depth;
    cg_buffer.sample();
  endfunction

  virtual function void sample_link(ualink_dl_link_status status);
    m_from   = status.from_state;
    m_to     = status.to_state;
    m_reason = status.reason;
    cg_link.sample();
  endfunction

endclass: ualink_dl_llr_coverage

`endif // UALINK_DL_LLR_COVERAGE_SV
