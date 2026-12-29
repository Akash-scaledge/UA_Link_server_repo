`ifndef UALINK_DL_LLR_COVERAGE_SV
`define UALINK_DL_LLR_COVERAGE_SV

// ----------------------------------------------------------------------------
// Functional coverage of the Release 2 parts of one endpoint. It is only created
// when cfg.llr_enable is 1, so the Release 1 coverage figures do not change.
// ----------------------------------------------------------------------------
class ualink_dl_llr_coverage extends uvm_component;

  `uvm_component_utils(ualink_dl_llr_coverage)

  protected bit [1:0]               m_source;       // 0 NOP, 1 new payload, 2 replayed payload
  protected bit [2:0]               m_op;
  protected bit [8:0]               m_seq_no;
  protected ualink_dl_state_e       m_from, m_to;
  protected ualink_dl_link_reason_e m_reason;
  protected int unsigned            m_removed;
  protected bit                     m_ack_in_range;
  protected int unsigned            m_used, m_depth;
  protected bit                     m_rx_replay, m_rx_ambiguous;
  protected ualink_dl_llr_result_e  m_rx_result;
  protected bit [1:0]               m_request;
  protected int unsigned            m_length;
  protected bit                     m_restart;

  covergroup cg_tx;
    option.per_instance = 1;
    cp_source: coverpoint m_source { bins nop = {0};  bins new_payload = {1};  bins replayed = {2}; }
    cp_header: coverpoint m_op {
      bins explicit_org = {UALINK_DL_OP_ORIGINAL};
      bins explicit_rpy = {UALINK_DL_OP_REPLAY};
      bins ack          = {UALINK_DL_OP_ACK};
      bins request      = {UALINK_DL_OP_REQUEST};
    }
    cp_seq:    coverpoint m_seq_no { bins first = {1};  bins middle = {[2:510]};  bins last = {511}; }
    x_source_header: cross cp_source, cp_header {
      ignore_bins not_replayed = binsof(cp_header.explicit_rpy) && (binsof(cp_source.nop) || binsof(cp_source.new_payload));
      ignore_bins not_original = binsof(cp_header.explicit_org) && binsof(cp_source.replayed);
    }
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
      bins ack_timeout  = {UALINK_DL_WHY_ACK_TIMEOUT};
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

  covergroup cg_rx;
    option.per_instance = 1;
    cp_state:  coverpoint {m_rx_replay, m_rx_ambiguous} {
      bins in_order = {2'b00};  bins ambiguous = {2'b01};  bins replay = {2'b10};  bins replay_ambiguous = {2'b11};
    }
    cp_result: coverpoint m_rx_result {
      bins accept     = {UALINK_DL_LLR_ACCEPT};      bins recover = {UALINK_DL_LLR_RECOVER};
      bins bad_crc    = {UALINK_DL_LLR_BAD_CRC};     bins drop    = {UALINK_DL_LLR_DROP};
      bins unexpected = {UALINK_DL_LLR_UNEXPECTED};  bins limit   = {UALINK_DL_LLR_LIMIT};
    }
  endgroup

  covergroup cg_request;                   // received Replay Requests
    option.per_instance = 1;
    cp_request: coverpoint m_request { bins valid = {0};  bins bad_number = {1};  bins in_window = {2}; }
  endgroup

  covergroup cg_replay;
    option.per_instance = 1;
    cp_length:  coverpoint m_length { bins one = {1};  bins few = {[2:7]};  bins many = {[8:255]}; }
    cp_whole:   coverpoint (m_length == m_used)  { bins part = {0};  bins whole_buffer = {1}; }
    cp_restart: coverpoint m_restart             { bins first = {0};  bins restart = {1}; }
  endgroup

  covergroup cg_replay_cancelled;
    option.per_instance = 1;
    cp_cancelled: coverpoint m_restart { bins by_ack = {[0:1]}; }
  endgroup

  function new(string name = "ualink_dl_llr_coverage", uvm_component parent = null);
    super.new(name, parent);
    cg_tx   = new();
    cg_link = new();
    cg_ack         = new();
    cg_ack_ignored = new();
    cg_buffer      = new();
    cg_rx          = new();
    cg_request     = new();
    cg_replay      = new();
    cg_replay_cancelled = new();
  endfunction

  virtual function void sample_tx(ualink_dl_flit_hdr_t hdr, bit is_replayed, bit [8:0] seq_no);
    m_source  = !hdr.payload ? 0 : is_replayed ? 2 : 1;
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

  virtual function void sample_rx(ualink_dl_llr_result_e result, bit in_replay, bit ambiguous);
    m_rx_result    = result;
    m_rx_replay    = in_replay;
    m_rx_ambiguous = ambiguous;
    cg_rx.sample();
  endfunction

  // 0 valid, 1 ignored because of its number, 2 ignored by the window
  virtual function void sample_request(bit [1:0] kind);
    m_request = kind;
    cg_request.sample();
  endfunction

  virtual function void sample_replay(int unsigned length, int unsigned used, bit restart);
    m_length  = length;
    m_used    = used;
    m_restart = restart;
    cg_replay.sample();
  endfunction

  virtual function void sample_replay_cancelled();
    m_restart = 0;
    cg_replay_cancelled.sample();
  endfunction

  virtual function void sample_link(ualink_dl_link_status status);
    m_from   = status.from_state;
    m_to     = status.to_state;
    m_reason = status.reason;
    cg_link.sample();
  endfunction

endclass: ualink_dl_llr_coverage

`endif // UALINK_DL_LLR_COVERAGE_SV
